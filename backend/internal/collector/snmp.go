package collector

import (
	"context"
	"errors"
	"maps"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	g "github.com/gosnmp/gosnmp"
	"pom/internal/config"
	"pom/internal/model"
)

type snmpAdapter struct {
	device   config.Device
	last     time.Time
	ticks    uint64
	previous map[int]sample
}

type sample struct {
	name   string
	rx, tx counter
}
type counter struct {
	value uint64
	width int
}

// 其他采集器同样使用字节/秒。仅在一次 32 位回绕可解释时补差。
func (c counter) rate(old counter, seconds float64, speed uint64) float64 {
	if seconds <= 0 || c.width == 0 || c.width != old.width {
		return 0
	}
	delta := c.value - old.value
	if c.value < old.value {
		if c.width != 32 || old.value < 1<<31 {
			return 0
		}
		delta = uint64(uint32(delta))
		if speed > 0 && float64(delta) > seconds*float64(speed)*125000*1.1 {
			return 0
		}
	}
	return float64(delta) / seconds
}

func (a *snmpAdapter) Do(context.Context, Command) (any, error) { return nil, ErrInvalid }

func (a *snmpAdapter) client(ctx context.Context) *g.GoSNMP {
	u, _ := url.Parse(a.device.URL)
	port, _ := strconv.Atoi(u.Port())
	if port == 0 {
		port = 161
	}
	s := a.device.SNMP
	c := &g.GoSNMP{Target: u.Hostname(), Port: uint16(port), Context: ctx, Timeout: 2 * time.Second, Retries: 1, MaxRepetitions: 12, Version: g.Version2c, Community: s.Community}
	if s.Version == "v3" {
		c.Version = g.Version3
		c.Community = ""
		c.SecurityModel = g.UserSecurityModel
		c.MsgFlags = g.AuthNoPriv
		if s.PrivProto != "NONE" {
			c.MsgFlags = g.AuthPriv
		}
		c.SecurityParameters = &g.UsmSecurityParameters{UserName: a.device.Username,
			AuthenticationProtocol:   map[string]g.SnmpV3AuthProtocol{"MD5": g.MD5, "SHA": g.SHA, "SHA256": g.SHA256}[s.AuthProto],
			AuthenticationPassphrase: s.AuthPass,
			PrivacyProtocol:          map[string]g.SnmpV3PrivProtocol{"NONE": g.NoPriv, "DES": g.DES, "AES": g.AES}[s.PrivProto],
			PrivacyPassphrase:        s.PrivPass}
	}
	return c
}

const (
	systemOID   = ".1.3.6.1.2.1.1."
	ifTable     = ".1.3.6.1.2.1.2.2.1."
	ifXTable    = ".1.3.6.1.2.1.31.1.1.1."
	huaweiPower = ".1.3.6.1.4.1.2011.5.25.195.3.1.10"
	mainPower   = ".1.3.6.1.2.1.105.1.3.1.1.4"
)

type column map[int]any
type table map[string]column

func (t table) count(index int, hc, low string) counter {
	if v, ok := t[ifXTable+hc][index].(uint64); ok {
		return counter{v, 64}
	}
	if v, ok := t[ifTable+low][index]; ok {
		return counter{g.ToBigInt(v).Uint64(), 32}
	}
	return counter{}
}

func snmpText(v any) string {
	b, _ := v.([]byte)
	return strings.TrimSpace(string(b))
}

func portName(v any) string {
	name := strings.TrimSpace(strings.Trim(snmpText(v), "\x00"))
	switch strings.ToLower(name) {
	case "-", "--", "n/a", "unknown", "null", "null0":
		return ""
	}
	return name
}

// 虚拟口仍可单独查看和置顶，整机汇总只计一次底层端口流量。
func virtualSwitchPort(p model.Port) bool {
	switch p.Type {
	case "24", "53", "131", "135", "136", "161", "209": // 回环、虚拟口、隧道、VLAN、聚合口、网桥
		return true
	}
	// 部分设备不支持 ifType，或将逻辑接口也标为以太网。
	name := strings.ToLower(strings.TrimSpace(p.Name))
	for _, prefix := range []string{"loopback", "null", "vlan", "eth-trunk", "ethtrunk", "port-channel", "portchannel", "bridge", "br-", "bond", "tunnel"} {
		if strings.HasPrefix(name, prefix) {
			return true
		}
	}
	switch strings.TrimRight(name, "0123456789") {
	case "lo", "br", "po", "ae":
		return true
	}
	if _, sub, ok := strings.Cut(name, "."); ok {
		_, err := strconv.ParseUint(sub, 10, 32)
		return err == nil
	}
	return false
}

func (a *snmpAdapter) ports(t table, ticks uint64, now time.Time) []model.Port {
	// 优先保留原有 ifDescr，描述缺失或重复时用 ifName 区分端口。
	names := map[int]string{}
	counts := map[string]int{}
	for i, v := range t[ifTable+"2"] {
		name := portName(v)
		if i > 0 && name != "" {
			names[i] = name
			counts[name]++
		}
	}
	for i, v := range t[ifXTable+"1"] {
		if i > 0 && (names[i] == "" || counts[names[i]] > 1) {
			if name := portName(v); name != "" {
				names[i] = name
			}
		}
	}
	next := map[int]sample{}
	ports := []model.Port{}
	seen := map[string]bool{}
	for _, i := range slices.Sorted(maps.Keys(names)) {
		name := names[i]
		if seen[name] {
			continue
		}
		seen[name] = true
		n := func(col string) uint64 { return g.ToBigInt(t[col][i]).Uint64() }
		s := sample{name, t.count(i, "6", "10"), t.count(i, "10", "16")}
		next[i] = s
		p := model.Port{Index: i, Name: name, Alias: snmpText(t[ifXTable+"18"][i]), Type: strconv.FormatUint(n(ifTable+"3"), 10), Running: n(ifTable+"8") == 1, SpeedMbps: n(ifXTable + "15"), RxBytes: s.rx.value, TxBytes: s.tx.value}
		if p.SpeedMbps == 0 {
			p.SpeedMbps = n(ifTable+"5") / 1000000
		}
		if old, ok := a.previous[i]; ok && old.name == name && ticks >= a.ticks && p.Running {
			dt := now.Sub(a.last).Seconds()
			p.RxBps = s.rx.rate(old.rx, dt, p.SpeedMbps)
			p.TxBps = s.tx.rate(old.tx, dt, p.SpeedMbps)
		}
		ports = append(ports, p)
	}
	if len(ports) > 0 {
		a.previous, a.last, a.ticks = next, now, ticks
	}
	return ports
}

func (a *snmpAdapter) Poll(ctx context.Context) (any, error) {
	c := a.client(ctx)
	if err := c.Connect(); err != nil {
		return nil, errors.New("SNMP connection failed")
	}
	defer c.Conn.Close()
	pkt, err := c.Get([]string{systemOID + "5.0", systemOID + "1.0", systemOID + "3.0"})
	if err != nil {
		return nil, errors.New("SNMP system query failed: " + err.Error())
	}
	if pkt.Error != g.NoError {
		return nil, errors.New("SNMP system query failed: " + pkt.Error.String())
	}
	if len(pkt.Variables) != 3 {
		return nil, errors.New("SNMP system query failed: unexpected response count")
	}
	v := pkt.Variables
	ticks := g.ToBigInt(v[2].Value).Uint64()
	sw := model.Switch{SysName: snmpText(v[0].Value), SysDescr: snmpText(v[1].Value), UptimeSec: int64(ticks / 100)}
	t := table{}
	for _, oid := range []string{ifTable + "2", ifXTable + "1", ifXTable + "18", ifTable + "3", ifTable + "8", ifXTable + "15", ifTable + "5", ifXTable + "6", ifXTable + "10", ifTable + "10", ifTable + "16"} {
		col := column{}
		err = c.BulkWalk(oid, func(p g.SnmpPDU) error {
			i, e := strconv.Atoi(strings.TrimPrefix(p.Name, oid+"."))
			if e == nil && i > 0 && p.Value != nil {
				col[i] = p.Value
			}
			return nil
		})
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		if err == nil {
			t[oid] = col
		}
	}
	sw.Interfaces = a.ports(t, ticks, time.Now())
	if len(sw.Interfaces) == 0 {
		return nil, errors.New("SNMP interface table unavailable")
	}
	// PoE 是可选数据，限制探测时间，避免不响应的 OID 拖慢轮询。
	powerCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	c.Context, c.Timeout, c.Retries = powerCtx, time.Second, 0
	readPower(c.BulkWalk, &sw)
	return sw, nil
}

// 华为按 ifIndex 上报 mW，标准 POWER-ETHERNET-MIB 按供电组上报 W。
func readPower(walk func(string, g.WalkFunc) error, sw *model.Switch) {
	read := func(oid string) (map[int]int64, error) {
		values := map[int]int64{}
		err := walk(oid, func(p g.SnmpPDU) error {
			suffix, ok := strings.CutPrefix(p.Name, oid+".")
			if !ok || p.Value == nil || (p.Type != g.Integer && p.Type != g.Gauge32) {
				return nil
			}
			i, err := strconv.Atoi(suffix)
			n := g.ToBigInt(p.Value).Int64()
			if err == nil && i > 0 && n >= 0 {
				values[i] = n
			}
			return nil
		})
		return values, err
	}

	milliwatts, err := read(huaweiPower)
	var sum int64
	matched := false
	for i := range sw.Interfaces {
		p := &sw.Interfaces[i]
		if mw, ok := milliwatts[p.Index]; ok {
			p.PoeW = float64(mw) / 1000
			sum += mw
			matched = true
		}
	}
	sw.PoeTotalW = float64(sum) / 1000
	if matched && err == nil {
		return
	}

	// 端口表中途失败时保留已读数据，完整的供电组总功率优先。
	if groups, err := read(mainPower); err == nil && len(groups) > 0 {
		sw.PoeTotalW = 0
		for _, watts := range groups {
			sw.PoeTotalW += float64(watts)
		}
	}
}
