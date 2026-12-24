// package config reads the server's settings from the environment. a value
// that makes no sense stops the server: starting with a guess instead would
// hide it.
package config

import (
	"fmt"
	"net/netip"
	"strconv"
	"strings"
)

type Config struct {
	Address      string
	DatabasePath string
	// APIKey keeps strangers off a private server. empty: open to everyone
	APIKey          string
	RateLimitPerMin int
	// TrustedProxies are the reverse proxies whose word is taken for who is calling
	TrustedProxies []netip.Prefix
}

// Load reads the settings with getenv, os.Getenv outside the tests.
func Load(getenv func(string) string) (Config, error) {
	or := func(name, otherwise string) string {
		if v := strings.TrimSpace(getenv(name)); v != "" {
			return v
		}
		return otherwise
	}
	c := Config{
		Address:      or("SERVER_ADDRESS", ":8080"),
		DatabasePath: or("DATABASE_PATH", "rush-fracture.db"),
		APIKey:       or("API_KEY", ""),
	}
	var err error
	if c.RateLimitPerMin, err = strconv.Atoi(or("RATE_LIMIT_PER_MIN", "120")); err != nil || c.RateLimitPerMin < 1 {
		return c, fmt.Errorf("RATE_LIMIT_PER_MIN must be a whole number above zero")
	}
	for _, one := range strings.Split(or("TRUSTED_PROXIES", ""), ",") {
		if one = strings.TrimSpace(one); one == "" {
			continue
		}
		p, err := parsePrefix(one)
		if err != nil {
			return c, fmt.Errorf("TRUSTED_PROXIES: %q is neither an address nor a range", one)
		}
		c.TrustedProxies = append(c.TrustedProxies, p)
	}
	return c, nil
}

func parsePrefix(s string) (netip.Prefix, error) {
	if a, err := netip.ParseAddr(s); err == nil {
		return a.Prefix(a.BitLen())
	}
	return netip.ParsePrefix(s)
}
