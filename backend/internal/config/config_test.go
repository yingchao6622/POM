package config

import (
	"testing"
	"time"
)

func TestOverrides(t *testing.T) {
	t.Setenv("POM_DEMO", "false")
	t.Setenv("POM_LISTEN", "127.0.0.1:9000")
	t.Setenv("POM_API_TOKEN", "key")
	t.Setenv("POM_RETENTION", "{raw: 12h}")
	c, e := Load("../../config.example.yaml")
	if e != nil || len(c.Devices) != 5 || c.Devices[1].APIKey != "replace-me" || c.Server.Token != "key" || c.Server.Listen != "127.0.0.1:9000" || c.Retention.Raw != 12*time.Hour || c.Retention.Five != 720*time.Hour {
		t.Fatal(e, "unexpected configuration")
	}
	t.Setenv("POM_DEVICES", "[{id: x, type: pve, url: 'https://pve'}, {id: x, type: openwrt, url: 'https://router'}]")
	if _, e = Load("../../config.example.yaml"); e == nil {
		t.Fatal("accepted duplicate ID")
	}
}
