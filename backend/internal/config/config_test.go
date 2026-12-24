package config

import (
	"fmt"
	"testing"
)

func env(pairs map[string]string) func(string) string {
	return func(name string) string { return pairs[name] }
}

func TestDefaults(t *testing.T) {
	c, err := Load(env(nil))
	if err != nil || c.Address != ":8080" || c.DatabasePath != "rush-fracture.db" || c.APIKey != "" || c.RateLimitPerMin != 120 || c.TrustedProxies != nil {
		t.Errorf("got %+v (%v)", c, err)
	}
}

func TestSettings(t *testing.T) {
	c, err := Load(env(map[string]string{
		"SERVER_ADDRESS": "127.0.0.1:9000", "DATABASE_PATH": "/data/x.db", "API_KEY": " secret\n",
		"RATE_LIMIT_PER_MIN": "30", "TRUSTED_PROXIES": "10.0.0.0/8, 192.0.2.4,, ::1",
	}))
	if err != nil {
		t.Fatal(err)
	}
	if c.Address != "127.0.0.1:9000" || c.DatabasePath != "/data/x.db" || c.APIKey != "secret" || c.RateLimitPerMin != 30 {
		t.Errorf("got %+v", c)
	}
	if got := fmt.Sprint(c.TrustedProxies); got != "[10.0.0.0/8 192.0.2.4/32 ::1/128]" {
		t.Errorf("got %s", got)
	}
}

func TestNonsenseIsRefused(t *testing.T) {
	for name, value := range map[string]string{
		"RATE_LIMIT_PER_MIN": "lots",
		"TRUSTED_PROXIES":    "10.0.0.0/8,proxy.local",
	} {
		if _, err := Load(env(map[string]string{name: value})); err == nil {
			t.Errorf("%s=%s was accepted", name, value)
		}
	}
	if _, err := Load(env(map[string]string{"RATE_LIMIT_PER_MIN": "0"})); err == nil {
		t.Error("a limit of nothing was accepted")
	}
}
