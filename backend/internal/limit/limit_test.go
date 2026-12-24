package limit

import (
	"encoding/binary"
	"net/http"
	"net/netip"
	"testing"
	"time"
)

// a Limit whose clock the test holds
func held(n int, period time.Duration) (l *Limit, wait func(time.Duration)) {
	l = New(n, period)
	now := time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)
	l.now = func() time.Time { return now }
	return l, func(d time.Duration) { now = now.Add(d) }
}

func TestAllowanceRunsOutAndRefills(t *testing.T) {
	l, wait := held(3, time.Minute)
	who := netip.MustParseAddr("203.0.113.7")
	for i := range 3 {
		if !l.Take(who) {
			t.Fatalf("take %d should be allowed", i+1)
		}
	}
	if l.Take(who) {
		t.Error("the fourth should not be")
	}
	l.GiveBack(who)
	if !l.Take(who) || l.Take(who) {
		t.Error("one given back is one more")
	}
	if !l.Take(netip.MustParseAddr("203.0.113.8")) {
		t.Error("the neighbour has an allowance of its own")
	}
	wait(20 * time.Second)
	if !l.Take(who) || l.Take(who) {
		t.Error("a third of the period gives back one of three")
	}
	wait(time.Hour)
	for range 3 {
		if !l.Take(who) {
			t.Error("it should be full again")
		}
	}
	if l.Take(who) {
		t.Error("an hour away must not save up more than one period")
	}
	wait(time.Hour)
	l.GiveBack(who)
	for range 3 {
		l.Take(who)
	}
	if l.Take(who) {
		t.Error("nothing was taken, so there was nothing to give back")
	}
}

func TestOneCustomerIsOneAddress(t *testing.T) {
	l, _ := held(1, time.Minute)
	for _, c := range []struct {
		first, second string
		same          bool
	}{
		{"2001:db8:1:2::1", "2001:db8:1:2:ffff::9", true}, // the same /64
		{"2001:db8:1:3::1", "2001:db8:1:4::1", false},
		{"198.51.100.1", "::ffff:198.51.100.1", true}, // ipv4 written as ipv6
		{"198.51.100.2", "198.51.100.3", false},
	} {
		l.Take(netip.MustParseAddr(c.first))
		if allowed := l.Take(netip.MustParseAddr(c.second)); allowed == c.same {
			t.Errorf("%s after %s: allowed is %v", c.second, c.first, allowed)
		}
	}
}

func TestAFloodFromEverywhere(t *testing.T) {
	l, wait := held(2, time.Minute)
	address := func(i int) netip.Addr {
		var b [4]byte
		binary.BigEndian.PutUint32(b[:], uint32(10<<24+i))
		return netip.AddrFrom4(b)
	}
	regular := netip.MustParseAddr("203.0.113.7")
	l.Take(regular)
	for i := range maxKnown * 2 {
		l.Take(address(i))
	}
	if len(l.known) > maxKnown {
		t.Errorf("%d addresses remembered", len(l.known))
	}
	if !l.Take(regular) {
		t.Error("someone who was here before the flood lost their allowance to it")
	}
	if l.Take(address(maxKnown * 3)) {
		t.Error("the newcomers' shared allowance should be used up")
	}
	wait(2 * time.Minute)
	if !l.Take(address(maxKnown*3)) || len(l.known) != 1 {
		t.Errorf("after the flood %d addresses are remembered", len(l.known))
	}
}

func TestAddress(t *testing.T) {
	proxies := []netip.Prefix{netip.MustParsePrefix("10.0.0.0/8"), netip.MustParsePrefix("::1/128")}
	for _, c := range []struct {
		what, remote string
		forwarded    []string
		want         string
	}{
		{"straight to us", "203.0.113.7:5000", nil, "203.0.113.7"},
		{"ipv4 on an ipv6 socket", "[::ffff:203.0.113.7]:5000", nil, "203.0.113.7"},
		{"a made up header", "203.0.113.7:5000", []string{"1.2.3.4"}, "203.0.113.7"},
		{"through the proxy", "10.0.0.2:80", []string{"203.0.113.7"}, "203.0.113.7"},
		{"a made up header through the proxy", "10.0.0.2:80", []string{"1.2.3.4, 203.0.113.7"}, "203.0.113.7"},
		{"the header sent twice", "10.0.0.2:80", []string{"1.2.3.4", "203.0.113.7"}, "203.0.113.7"},
		{"through two proxies", "[::1]:80", []string{"1.2.3.4, 203.0.113.7, 10.0.0.9"}, "203.0.113.7"},
		{"a proxy that says nothing", "10.0.0.2:80", nil, "10.0.0.2"},
		{"a proxy that says nonsense", "10.0.0.2:80", []string{"unknown"}, "10.0.0.2"},
		{"no address at all", "pipe", nil, "invalid IP"},
	} {
		r := &http.Request{RemoteAddr: c.remote, Header: http.Header{"X-Forwarded-For": c.forwarded}}
		if got := Address(r, proxies).String(); got != c.want {
			t.Errorf("%s: got %s, want %s", c.what, got, c.want)
		}
	}
}
