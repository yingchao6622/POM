package config

import (
	"fmt"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

type SNMP struct {
	Version   string `json:"version"`
	Community string `json:"community"`
	Username  string `json:"username"`
	AuthProto string `json:"auth_proto" yaml:"auth_proto"`
	AuthPass  string `json:"auth_pass" yaml:"auth_pass"`
	PrivProto string `json:"priv_proto" yaml:"priv_proto"`
	PrivPass  string `json:"priv_pass" yaml:"priv_pass"`
}

type Device struct {
	SNMP     SNMP   `json:"snmp"`
	ID       string `json:"id"`
	Name     string `json:"name"`
	Type     string `json:"type"`
	URL      string `json:"url"`
	Username string `json:"username"`
	Password string `json:"password"`
	Token    string `json:"token"`
	APIKey   string `yaml:"api_key" json:"api_key"`
	Insecure bool   `yaml:"insecure_skip_verify" json:"insecure_skip_verify"`
	Enabled  *bool  `json:"enabled"`
}

func (d Device) IsEnabled() bool { return d.Enabled == nil || *d.Enabled }

var variable = regexp.MustCompile(`\$\{([A-Za-z_][A-Za-z0-9_]*)(:-([^}]*))?\}`)

func expand(s string) string {
	return variable.ReplaceAllStringFunc(s, func(match string) string {
		parts := variable.FindStringSubmatch(match)
		if value := os.Getenv(parts[1]); value != "" {
			return value
		}
		return parts[3]
	})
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
	AutoDemo bool `yaml:"-"`
	Demo     bool
	Server   struct {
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
	data, e := os.ReadFile(path)
	missing := os.IsNotExist(e)
	if !missing {
		if e != nil {
			return c, e
		}
		dec := yaml.NewDecoder(strings.NewReader(expand(string(data))))
		dec.KnownFields(true)
		if e = dec.Decode(&c); e != nil {
			return c, e
		}
	}
	for key, v := range map[string]*string{"LISTEN": &c.Server.Listen, "API_TOKEN": &c.Server.Token, "DATABASE": &c.Server.Database} {
		if s, ok := os.LookupEnv("POM_" + key); ok {
			*v = s
		}
	}
	if _, set := os.LookupEnv("POM_LISTEN"); missing && !set && c.Server.Token == "" {
		c.Server.Listen = "127.0.0.1:8080"
	}
	if v, ok := os.LookupEnv("POM_DB_PATH"); ok {
		c.Server.Database = v
	}
	if v, ok := os.LookupEnv("POM_DEMO"); ok {
		c.Demo, e = strconv.ParseBool(v)
		if e != nil {
			return c, fmt.Errorf("invalid POM_DEMO: %w", e)
		}
	}
	if v, ok := os.LookupEnv("POM_INTERVAL"); ok {
		c.Interval, e = time.ParseDuration(v)
		if e != nil {
			return c, fmt.Errorf("invalid POM_INTERVAL: %w", e)
		}
	}
	for key, v := range map[string]any{"DEVICES": &c.Devices, "RETENTION": &c.Retention, "ALERTING": &c.Alerting} {
		if s, ok := os.LookupEnv("POM_" + key); ok {
			if e = yaml.Unmarshal([]byte(s), v); e != nil {
				return c, e
			}
		}
	}
	if c.Interval <= 0 || c.Retention.Raw <= 0 || c.Retention.Five <= 0 || c.Retention.Hour <= 0 || c.Alerting.Cooldown < 0 || c.Server.Listen == "" || c.Server.Database == "" {
		return c, fmt.Errorf("invalid server or durations")
	}
	if _, set := os.LookupEnv("POM_DEMO"); missing && !set && len(c.Devices) == 0 {
		c.AutoDemo = true
		c.Demo = true
	}
	if c.Demo {
		c.Devices = nil
		for i, t := range []string{"pve", "truenas", "mikrotik", "openwrt", "openclash"} {
			c.Devices = append(c.Devices, Device{ID: t, Name: []string{"Lab Cluster", "TrueNAS SCALE", "Core Router", "OpenWrt", "Mihomo"}[i], Type: t})
		}
		c.Devices = append(c.Devices, Device{ID: "huawei-sw", Name: "华为 S5735-L24P4X", Type: "snmp"})
		return c, nil
	}
	seen := map[string]bool{}
	for i := range c.Devices {
		d := &c.Devices[i]
		if seen[d.ID] {
			return c, fmt.Errorf("device #%d: duplicate device id", i)
		}
		if err := d.Validate(); err != nil {
			return c, fmt.Errorf("device #%d: %w", i, err)
		}
		seen[d.ID] = true
	}
	return c, nil
}

// Validate 的错误会返回给客户端，不包含输入值或底层解析错误。
func (d *Device) Validate() error {
	if d.Type == "snmp" && !strings.Contains(d.URL, "://") {
		d.URL = "snmp://" + d.URL
	}
	u, err := url.Parse(d.URL)
	badID := strings.ContainsAny(d.ID, "/ \\#?\t\r\n") || d.ID == "" || d.ID == "." || d.ID == ".."
	if badID {
		return fmt.Errorf("invalid device id")
	}
	if err != nil || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		return fmt.Errorf("invalid device URL")
	}
	snmpURL := d.Type == "snmp" && (u.Scheme == "snmp" || u.Scheme == "udp")
	if !snmpURL && u.Scheme != "http" && u.Scheme != "https" {
		return fmt.Errorf("invalid URL scheme")
	}

	if d.Name == "" {
		d.Name = d.ID
	}
	switch d.Type {
	case "snmp":
		if u.Path != "" && u.Path != "/" || strings.HasSuffix(u.Host, ":") {
			return fmt.Errorf("invalid SNMP target")
		}
		if u.Port() != "" {
			if n, e := strconv.ParseUint(u.Port(), 10, 16); e != nil || n == 0 {
				return fmt.Errorf("invalid port")
			}
		}
		return d.validateSNMP()
	case "pve", "truenas", "mikrotik", "openwrt", "openclash":
	default:
		return fmt.Errorf("unknown device type")
	}
	return nil
}

func (d *Device) validateSNMP() error {
	a := &d.SNMP
	if a.Username != "" {
		d.Username = a.Username
	}
	a.Username = d.Username
	a.Version = strings.ToLower(a.Version)
	if a.Version == "" {
		a.Version = "v2c"
	}
	a.AuthProto = strings.ToUpper(a.AuthProto)
	a.PrivProto = strings.ToUpper(a.PrivProto)
	if a.Version == "v2c" {
		if strings.TrimSpace(a.Community) == "" {
			return fmt.Errorf("SNMP community is required")
		}
		return nil
	}
	if a.PrivProto == "" {
		a.PrivProto = "NONE"
	}

	if a.Version != "v3" {
		return fmt.Errorf("invalid SNMP version")
	}
	if strings.TrimSpace(d.Username) == "" || len(d.Username) > 32 {
		return fmt.Errorf("invalid SNMP username")
	}
	if (a.AuthProto != "MD5" && a.AuthProto != "SHA" && a.AuthProto != "SHA256") || len(a.AuthPass) < 8 {
		return fmt.Errorf("invalid SNMP authentication settings")
	}
	if a.PrivProto != "NONE" && ((a.PrivProto != "DES" && a.PrivProto != "AES") || len(a.PrivPass) < 8) {
		return fmt.Errorf("invalid SNMP privacy settings")
	}
	return nil
}
