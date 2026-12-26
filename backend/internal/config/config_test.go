package config

import (
	"os"
	"path/filepath"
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

func TestOptionalFile(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.yaml")
	c, err := Load(path)
	if err != nil || c.Server.Listen != "127.0.0.1:8080" || !c.AutoDemo || !c.Demo || len(c.Devices) != 6 {
		t.Fatal("expected automatic demo", err)
	}
	t.Setenv("POM_DATABASE", "old")
	t.Setenv("POM_DB_PATH", "new")
	t.Setenv("POM_DEMO", "false")
	t.Setenv("POM_INTERVAL", "2m")
	c, err = Load(path)
	if err != nil || c.Demo || len(c.Devices) != 0 || c.Server.Database != "new" || c.Interval != 2*time.Minute {
		t.Fatal("invalid overrides", err)
	}
	t.Setenv("POM_INTERVAL", "0s")
	if _, err = Load(path); err == nil {
		t.Fatal("accepted zero interval")
	}
}

func TestInterpolation(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.yaml")
	t.Setenv("LAB_KEY", "abc$123")
	t.Setenv("LAB_PORT", "")
	if err := os.WriteFile(path, []byte(`server:
  listen: ":${LAB_PORT:-8081}"
  api_token: '${LAB_KEY}'
interval: ${LAB_DELAY:-2s}
devices:
  - {id: lab, type: pve, url: 'https://lab', enabled: ${LAB_ENABLED:-false}}
`), 0600); err != nil {
		t.Fatal(err)
	}
	c, err := Load(path)
	if err != nil || c.Server.Listen != ":8081" || c.Server.Token != "abc$123" || c.Interval != 2*time.Second || c.Devices[0].IsEnabled() {
		t.Fatal("interpolation failed", err)
	}
}

func TestInvalidSNMP(t *testing.T) {
	for _, change := range []func(*Device){
		func(d *Device) { d.URL = "snmp://user:pass@switch" },
		func(d *Device) { d.URL = "snmp://switch:65536" },
		func(d *Device) { d.SNMP.Version = "v1" },
		func(d *Device) { d.SNMP.Username = "" },
		func(d *Device) { d.SNMP.AuthProto = "SHA512" },
		func(d *Device) { d.SNMP.AuthPass = "short" },
		func(d *Device) { d.SNMP.PrivProto = "bad" },
		func(d *Device) { d.SNMP.PrivPass = "" },
	} {
		d := Device{ID: "sw", Type: "snmp", URL: "snmp://switch", SNMP: SNMP{Version: "v3", Username: "pom", AuthProto: "SHA", AuthPass: "test-auth", PrivProto: "AES", PrivPass: "test-priv"}}
		change(&d)
		if d.Validate() == nil {
			t.Error("accepted invalid SNMP device")
		}
	}
}
