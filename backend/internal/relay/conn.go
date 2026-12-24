package relay

import (
	"io"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gorilla/websocket"
)

const (
	// one websocket message, header included
	maxFrame = 64 * 1024
	// the hello is a line of text
	maxHello = 1024

	// bytes waiting to be written to one connection before it is dropped.
	// room for everything a seat may have kept, and as much again
	maxQueue = 2 * maxKept

	// what the relay holds for everyone together, waiting or kept. past this,
	// whoever is behind by more than a fair share is let go
	maxHeld   = 128 << 20
	fairShare = 64 << 10

	helloTimeout = 10 * time.Second
	writeTimeout = 10 * time.Second
	closeTimeout = time.Second
	// either side sends something this often, and gives the other up after
	// hearing nothing for a few of these
	beat     = 3 * time.Second
	deadline = 4 * beat
)

// conn is one websocket. whatever is pushed goes out in order from its own
// goroutine, so a slow reader never holds up a sender.
type conn struct {
	ws   *websocket.Conn
	from netip.Prefix
	name string // the player's, when they proved who they are

	mu     sync.Mutex
	queue  []frame
	size   int // bytes in the queue, or taken from it and not sent yet
	ending bool
	why    string // it ends, for the close frame
	wake   chan struct{}
	held   *atomic.Int64 // the same for every connection, and what is kept
}

func newConn(ws *websocket.Conn, from netip.Prefix, name string, held *atomic.Int64) *conn {
	return &conn{ws: ws, from: from, name: name, held: held, wake: make(chan struct{}, 1)}
}

// pace is what one connection may send, a second and all at once.
type pace struct {
	bytes, bytesAtOnce, messages, messagesAtOnce float64
}

// in the busiest rooms played so far the host sent 50 KB and 450 messages a
// second, and each of the others 9 KB and 150. "at once" is for somebody who
// comes back and sends all that was kept meanwhile, and small enough that a
// room full of guests cannot fill the queue to their host.
var (
	hostPace  = pace{bytes: 1 << 20, bytesAtOnce: 2 << 20, messages: 3000, messagesAtOnce: 9000}
	guestPace = pace{bytes: 128 << 10, bytesAtOnce: 384 << 10, messages: 600, messagesAtOnce: 3000}
)

type budget struct {
	left, burst, rate float64
	at                time.Time
}

func tooMuch(size, most int, held *atomic.Int64) bool {
	return size > most || (size > fairShare && held.Load() > maxHeld)
}

func newBudget(rate, burst float64) budget {
	return budget{left: burst, burst: burst, rate: rate, at: time.Now()}
}

func (b *budget) spend(n int, now time.Time) bool {
	b.left = min(b.burst, b.left+now.Sub(b.at).Seconds()*b.rate) - float64(n)
	b.at = now
	return b.left >= 0
}

// push queues frames without ever waiting. a connection that has too much
// waiting already is closed instead: its seat is kept, so somebody who was
// only slow for a moment comes back and gets the rest.
func (c *conn) push(frames ...frame) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.ending {
		return
	}
	if tooMuch(c.size, maxQueue, c.held) {
		c.ending, c.queue = true, nil
		c.ws.Close() // do not wait for a write that is stuck
	} else {
		for _, f := range frames {
			c.count(f.size())
		}
		c.queue = append(c.queue, frames...)
	}
	c.stir()
}

func (c *conn) count(n int) {
	c.size += n
	c.held.Add(int64(n))
}

// finish closes the connection once what is queued has gone out, and says why.
func (c *conn) finish(why string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.ending {
		c.ending, c.why = true, why
	}
	c.stir()
}

func (c *conn) stir() {
	select {
	case c.wake <- struct{}{}:
	default:
	}
}

// writes until the connection breaks or is finished. onBeat runs every few
// seconds.
func (c *conn) write(onBeat func()) {
	defer func() {
		c.ws.Close()
		c.mu.Lock()
		defer c.mu.Unlock()
		c.ending, c.queue = true, nil
		c.count(-c.size)
	}()
	ticker := time.NewTicker(beat)
	defer ticker.Stop()
	for {
		select {
		case <-ticker.C:
			onBeat()
		case <-c.wake:
			c.mu.Lock()
			queue, ending, why := c.queue, c.ending, c.why
			c.queue = nil
			c.mu.Unlock()
			for i := range queue {
				if c.send(&queue[i]) != nil {
					return
				}
				c.mu.Lock()
				c.count(-queue[i].size())
				c.mu.Unlock()
				queue[i] = frame{}
			}
			if ending {
				c.ws.WriteControl(websocket.CloseMessage,
					websocket.FormatCloseMessage(websocket.CloseNormalClosure, why), time.Now().Add(writeTimeout))
				c.hearOut()
				return
			}
		}
	}
}

// closing a socket while something is still coming in resets it, and a reset
// takes away what the other side has not read yet: the reason. so wait a moment
// for them to close first.
func (c *conn) hearOut() {
	c.ws.SetReadDeadline(time.Now().Add(closeTimeout))
	io.CopyN(io.Discard, c.ws.NetConn(), maxQueue)
}

func (c *conn) send(f *frame) error {
	c.ws.SetWriteDeadline(time.Now().Add(writeTimeout))
	if f.text {
		return c.ws.WriteMessage(websocket.TextMessage, f.body)
	}
	w, err := c.ws.NextWriter(websocket.BinaryMessage)
	if err != nil {
		return err
	}
	if _, err := w.Write(f.head[:]); err != nil {
		return err
	}
	if _, err := w.Write(f.body); err != nil {
		return err
	}
	return w.Close()
}
