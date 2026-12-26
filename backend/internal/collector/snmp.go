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
	systemOID = ".1.3.6.1.2.1.1."
	ifTable   = ".1.3.6.1.2.1.2.2.1."
	ifXTable  = ".1.3.6.1.2.1.31.1.1.1."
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

func (a *snmpAdapter) ports(t table, ticks uint64, now time.Time) []model.Port {
	names := maps.Clone(t[ifTable+"2"])
	if names == nil {
		names = column{}
	}
	for i, v := range t[ifXTable+"1"] {
		if snmpText(names[i]) == "" {
			names[i] = v
		}
	}
	next := map[int]sample{}
	ports := []model.Port{}
	for _, i := range slices.Sorted(maps.Keys(names)) {
		name := snmpText(names[i])
		if name == "" {
			continue
		}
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
	readPower(c, &sw)
	return sw, nil
}

// 华为按 ifIndex 上报 mW，标准 POWER-ETHERNET-MIB 按供电组上报 W。
func readPower(c *g.GoSNMP, sw *model.Switch) {
	const huawei = ".1.3.6.1.4.1.2011.5.25.195.3.1.10"
	const mainPower = ".1.3.6.1.2.1.105.1.3.1.1.4"
	watts := map[int]float64{}
	err := c.BulkWalk(huawei, func(p g.SnmpPDU) error {
		i, e := strconv.Atoi(strings.TrimPrefix(p.Name, huawei+"."))
		if e == nil {
			watts[i] = max(0, float64(g.ToBigInt(p.Value).Int64())/1000)
		}
		return nil
	})
	if err == nil && len(watts) > 0 {
		for i := range sw.Interfaces {
			p := &sw.Interfaces[i]
			p.PoeW = watts[p.Index]
			sw.PoeTotalW += p.PoeW
		}
		return
	}
	var total float64
	if c.BulkWalk(mainPower, func(p g.SnmpPDU) error { total += float64(g.ToBigInt(p.Value).Uint64()); return nil }) == nil {
		sw.PoeTotalW = total
	}
}
