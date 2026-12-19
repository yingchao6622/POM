package config

import (
	"fmt"
	"net/url"
	"os"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

type Device struct {
	ID, Name, Type, URL, Username, Password, Token string
	APIKey                                         string `yaml:"api_key"`
	Insecure                                       bool   `yaml:"insecure_skip_verify"`
}

type Retention struct{ Raw, Five, Hour time.Duration }

type Channel struct {
	Type, URL, Token string
	ChatID           string `yaml:"chat_id"`
}

type Alerting struct {
	CPU, Memory, Disk float64
	Cooldown          time.Duration
	Channels          []Channel
}

type Config struct {
	Demo   bool
	Server struct {
		Listen, Database string
		Token            string `yaml:"api_token"`
	}
	Interval  time.Duration
	Retention Retention
	Alerting  Alerting
	Devices   []Device
}

func Load(path string) (Config, error) {
	c := Config{
		Interval:  10 * time.Second,
		Retention: Retention{24 * time.Hour, 720 * time.Hour, 8760 * time.Hour},
		Alerting:  Alerting{CPU: 90, Memory: 90, Disk: 90, Cooldown: 15 * time.Minute},
	}
	c.Server.Listen = ":8080"
	c.Server.Database = "data/pom.db"
	f, e := os.Open(path)
	if e != nil {
		return c, e
	}
	defer f.Close()
	dec := yaml.NewDecoder(f)
	dec.KnownFields(true)
	if e = dec.Decode(&c); e != nil {
		return c, e
	}
	for key, v := range map[string]*string{"LISTEN": &c.Server.Listen, "API_TOKEN": &c.Server.Token, "DATABASE": &c.Server.Database} {
		if s, ok := os.LookupEnv("POM_" + key); ok {
			*v = s
		}
	}
	for key, v := range map[string]any{"DEMO": &c.Demo, "INTERVAL": &c.Interval, "DEVICES": &c.Devices, "RETENTION": &c.Retention, "ALERTING": &c.Alerting} {
		if s, ok := os.LookupEnv("POM_" + key); ok {
			if e = yaml.Unmarshal([]byte(s), v); e != nil {
				return c, e
			}
		}
	}
	if c.Interval <= 0 || c.Retention.Raw <= 0 || c.Retention.Five <= 0 || c.Retention.Hour <= 0 || c.Alerting.Cooldown < 0 || c.Server.Listen == "" || c.Server.Database == "" {
		return c, fmt.Errorf("invalid server or durations")
	}
	if c.Demo {
		c.Devices = nil
		for i, t := range []string{"pve", "truenas", "mikrotik", "openwrt", "openclash"} {
			c.Devices = append(c.Devices, Device{ID: t, Name: []string{"Lab Cluster", "TrueNAS SCALE", "Core Router", "OpenWrt", "Mihomo"}[i], Type: t})
		}
		return c, nil
	}
	seen := map[string]bool{}
	for i := range c.Devices {
		d := &c.Devices[i]
		u, err := url.Parse(d.URL)
		badID := seen[d.ID] || strings.ContainsAny(d.ID, "/ ") || d.ID == "" || d.ID == "." || d.ID == ".."
		if badID || err != nil || u.Hostname() == "" || (u.Scheme != "http" && u.Scheme != "https") || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
			return c, fmt.Errorf("invalid device #%d URL or ID", i)
		}
		seen[d.ID] = true
		if d.Name == "" {
			d.Name = d.ID
		}
		switch d.Type {
		case "pve", "truenas", "mikrotik", "openwrt", "openclash":
		default:
			return c, fmt.Errorf("unknown device type %q", d.Type)
		}
	}
	return c, nil
}
