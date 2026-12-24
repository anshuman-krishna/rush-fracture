package relay

import (
	"net/netip"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

const (
	// one websocket message, header included
	maxFrame = 64 * 1024
	// the hello is a line of text
	maxHello = 1024

	// what one connection may send: far above what a full room needs, far
	// below what would crowd out the others
	byteRate     = 2 << 20 // a second
	byteBurst    = 4 << 20
	messageRate  = 3000
	messageBurst = 9000

	// bytes waiting to be written to one connection before it is dropped.
	// room for everything a seat may have kept, and as much again
	maxQueue = 2 * maxKept

	helloTimeout = 10 * time.Second
	writeTimeout = 10 * time.Second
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

	bytes, messages budget

	mu     sync.Mutex
	queue  []frame
	size   int
	ending bool
	wake   chan struct{}
}

func newConn(ws *websocket.Conn, from netip.Prefix, name string) *conn {
	now := time.Now()
	return &conn{
		ws: ws, from: from, name: name,
		bytes:    budget{left: byteBurst, burst: byteBurst, rate: byteRate, at: now},
		messages: budget{left: messageBurst, burst: messageBurst, rate: messageRate, at: now},
		wake:     make(chan struct{}, 1),
	}
}

type budget struct {
	left, burst, rate float64
	at                time.Time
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
	if c.size > maxQueue {
		c.ending, c.queue = true, nil
	} else {
		for _, f := range frames {
			c.size += f.size()
		}
		c.queue = append(c.queue, frames...)
	}
	c.stir()
}

// finish closes the connection once what is queued has gone out.
func (c *conn) finish() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.ending = true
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
	defer c.ws.Close()
	ticker := time.NewTicker(beat)
	defer ticker.Stop()
	for {
		select {
		case <-ticker.C:
			onBeat()
		case <-c.wake:
			c.mu.Lock()
			queue, ending := c.queue, c.ending
			c.queue, c.size = nil, 0
			c.mu.Unlock()
			for i := range queue {
				if c.send(&queue[i]) != nil {
					return
				}
			}
			if ending {
				c.ws.WriteControl(websocket.CloseMessage,
					websocket.FormatCloseMessage(websocket.CloseNormalClosure, ""), time.Now().Add(writeTimeout))
				return
			}
		}
	}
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
