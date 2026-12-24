// package limit slows down whoever asks for too much, by network address.
package limit

import (
	"net/http"
	"net/netip"
	"strings"
	"sync"
	"time"
)

// the most addresses one Limit keeps apart. when more than this are busy at
// once the newcomers share one allowance, so a flood from everywhere fills
// neither the memory nor the places of those who were here before it.
const maxKnown = 20_000

// Limit gives every address an allowance that refills at a steady rate.
type Limit struct {
	mu     sync.Mutex
	size   float64
	refill float64 // a second
	known  map[netip.Prefix]*allowance
	rest   allowance // shared by whoever does not fit in known
	tidied time.Time
	now    func() time.Time
}

type allowance struct {
	left float64
	at   time.Time
}

// New allows n in any one period, all at once if need be.
func New(n int, period time.Duration) *Limit {
	return &Limit{
		size:   float64(n),
		refill: float64(n) / period.Seconds(),
		known:  map[netip.Prefix]*allowance{},
		now:    time.Now,
	}
}

// Take uses up one of the address's allowance. false: there was none left.
func (l *Limit) Take(who netip.Addr) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	a := l.of(who)
	if a.left < 1 {
		return false
	}
	a.left--
	return true
}

// GiveBack undoes one Take, for an attempt that turned out not to count. asking
// first and taking afterwards would let everything through that comes in
// between.
func (l *Limit) GiveBack(who netip.Addr) {
	l.mu.Lock()
	defer l.mu.Unlock()
	a := l.of(who)
	a.left = min(l.size, a.left+1)
}

func (l *Limit) of(who netip.Addr) *allowance {
	key, now := Network(who), l.now()
	a := l.known[key]
	if a == nil {
		// going through them all is slow, so a flood cannot ask for it each time
		if len(l.known) >= maxKnown && now.Sub(l.tidied) > time.Second {
			l.forgetIdle(now)
			l.tidied = now
		}
		if len(l.known) < maxKnown {
			a = &allowance{left: l.size, at: now}
			l.known[key] = a
		} else {
			a = &l.rest
		}
	}
	l.fill(a, now)
	return a
}

func (l *Limit) fill(a *allowance, now time.Time) {
	a.left = min(l.size, a.left+now.Sub(a.at).Seconds()*l.refill)
	a.at = now
}

// an address whose allowance is full again is the same as one never seen
func (l *Limit) forgetIdle(now time.Time) {
	for key, a := range l.known {
		if l.fill(a, now); a.left >= l.size {
			delete(l.known, key)
		}
	}
}

// Network is what counts as one address: an ipv4 address, or the /64 that an
// ipv6 customer gets as a whole and can pick any address from.
func Network(a netip.Addr) netip.Prefix {
	a = a.Unmap().WithZone("")
	bits := a.BitLen()
	if a.Is6() {
		bits = 64
	}
	p, _ := a.Prefix(bits)
	return p
}

// Address is who a request comes from. behind a reverse proxy the connection
// is the proxy's and the real address is in X-Forwarded-For, but anybody can
// send that header, so it only counts when it comes from a proxy we know.
func Address(r *http.Request, proxies []netip.Prefix) netip.Addr {
	port, err := netip.ParseAddrPort(r.RemoteAddr)
	if err != nil {
		return netip.Addr{}
	}
	from := port.Addr().Unmap()
	hops := strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",")
	// every proxy adds the address it was called from at the end, so read
	// back from there and stop at the first one that is not ours
	for i := len(hops) - 1; i >= 0 && isOneOf(from, proxies); i-- {
		hop, err := netip.ParseAddr(strings.TrimSpace(hops[i]))
		if err != nil {
			break
		}
		from = hop.Unmap()
	}
	return from
}

func isOneOf(a netip.Addr, list []netip.Prefix) bool {
	for _, p := range list {
		if p.Contains(a) {
			return true
		}
	}
	return false
}
