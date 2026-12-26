package collector

import (
	"context"
	"fmt"
	"math"
	"slices"
	"strings"
	"time"

	"pom/internal/model"
)

const gib = 1 << 30

type demo struct {
	kind             string
	vm               map[string]string
	dismissed        bool
	disabled, closed map[string]bool
	selected         map[string]string
	groups           map[string][]string
	latency          map[string]int
	providers        map[string]string
	clash            model.Clash
	at               time.Time
}

func newDemo(kind string) *demo {
	return &demo{
		kind:     kind,
		vm:       map[string]string{},
		disabled: map[string]bool{},
		closed:   map[string]bool{},

		selected: map[string]string{"Proxy": "HK 01", "Streaming": "Tokyo 02", "GLOBAL": "Proxy"},

		groups: map[string][]string{
			"Proxy":     {"HK 01", "Tokyo 02", "SG 03", "DIRECT"},
			"Streaming": {"Tokyo 02", "SG 03", "Proxy"},
			"GLOBAL":    {"Proxy", "DIRECT"},
		},

		latency:   map[string]int{"HK 01": 29, "Tokyo 02": 62, "SG 03": 78, "DIRECT": 5},
		providers: map[string]string{"proxies": time.Now().UTC().Format(time.RFC3339), "rules": time.Now().UTC().Format(time.RFC3339)},

		clash: model.Clash{
			Version:       "v1.19.3",
			Mode:          "rule",
			AllowLan:      true,
			LogLevel:      "info",
			TunEnabled:    true,
			MemoryBytes:   74 << 20,
			UploadTotal:   8 * gib,
			DownloadTotal: 76 * gib,
		},
		at: time.Now(),
	}
}

func wave() float64 {
	t := float64(time.Now().UnixMilli()) / 1000
	return 0.5 + 0.32*math.Sin(t/13) + 0.15*math.Cos(t/3)
}

func (d *demo) Poll(context.Context) (any, error) {
	w := wave()
	up := int64(286000 + time.Now().Unix()%86400)
	switch d.kind {
	case "snmp":
		return demoSwitch(up, w), nil
	case "pve":
		c := model.Cluster{}
		for i, node := range []string{"pve-a", "pve-b", "pve-c"} {
			c.Nodes = append(c.Nodes, model.Node{
				Name:      node,
				Status:    "online",
				CPUPct:    11 + 30*w + float64(i)*7,
				MemUsed:   int64(22+i*8) * gib,
				MemTotal:  64 * gib,
				DiskUsed:  41 * gib,
				DiskTotal: 128 * gib,
				Uptime:    up,
				LoadAvg:   []float64{w * 4, 2.1, 1.8},
			})
			c.Storages = append(c.Storages, M{"node": node, "storage": "local-lvm", "disk": 370 * gib, "maxdisk": 900 * gib, "status": "available"})
			for j, kind := range []string{"qemu", "lxc"} {
				id := 100 + i*2 + j
				state := d.vm[fmt.Sprint(id)]
				if state == "" {
					state = "running"
				}
				r := model.Resource{
					VMID:     int64(id),
					Node:     node,
					Name:     []string{"ubuntu", "dns", "media", "git", "ha", "redis"}[id-100],
					Type:     kind,
					Status:   state,
					MemTotal: 4 * gib,
				}
				if state == "running" {
					r.CPUPct = 4 + 12*w
					r.MemUsed = 2 * gib
					r.NetIn = up * 74000
					r.NetOut = up * 4700
					r.DiskRead = 19 * gib
					r.DiskWrite = 8 * gib
					r.Uptime = up - 900
				}
				c.Resources = append(c.Resources, r)
			}
		}
		return c, nil
	case "truenas":
		t := model.NAS{
			Hostname:  "vault",
			Version:   "TrueNAS-SCALE-25.04",
			UptimeSec: up,
			CPUPct:    7 + w*20,
			MemUsed:   23 * gib,
			MemTotal:  32 * gib,
			Pools:     []model.Pool{{Name: "tank", Status: "ONLINE", Healthy: true, UsedBytes: 7200 * gib, TotalBytes: 12000 * gib, UsedPct: 60}},
			Alerts: []model.NASAlert{{
				UUID:      "scrub-01",
				Level:     "INFO",
				Formatted: "Scrub of pool tank finished",
				Datetime:  d.at.UTC().Format(time.RFC3339),
				Dismissed: d.dismissed,
			}},
		}
		for _, name := range []string{"sda", "sdb", "sdc", "sdd"} {
			t.Disks = append(t.Disks, model.Disk{Name: name, Model: "WD Red Plus", Serial: "WD-48" + name, SizeBytes: 4000 * gib, TempC: 34 + 4*w, SmartStatus: "PASSED"})
		}
		return t, nil
	case "mikrotik", "openwrt":
		names := []string{"ether1", "ether2", "bridge"}
		if d.kind == "openwrt" {
			names = []string{"wan", "br-lan"}
		}
		var list []model.Interface
		for j, n := range names {
			i := model.Interface{Name: n, Type: "ether", Running: !d.disabled[n], Disabled: d.disabled[n], RxBytes: up * 72900, TxBytes: up * 36000}
			if i.Running {
				i.RxBps = (300000 + w*6000000) / float64(j+1)
				i.TxBps = i.RxBps / 7
			}
			list = append(list, i)
		}
		if d.kind == "openwrt" {
			return model.Wrt{
				Hostname:   "edge",
				Model:      "GL-MT6000",
				Release:    "OpenWrt 24.10",
				UptimeSec:  up,
				Load:       []float64{w, 0.45, 0.29},
				MemUsed:    310 << 20,
				MemTotal:   gib,
				TempC:      51 + w*4,
				Interfaces: list,
			}, nil
		}
		return model.Router{
			Identity:   "gateway",
			BoardName:  "RB5009UG+S+",
			Version:    "7.18.2",
			Uptime:     "3d07:26:10",
			CPULoad:    7 + 18*w,
			MemUsed:    320 << 20,
			MemTotal:   gib,
			TempC:      42 + w*5,
			Interfaces: list,
			DHCPLeases: []M{{"address": "192.168.1.23", "host-name": "workstation", "status": "bound"}},
		}, nil
	}
	d.tick()
	return d.clash, nil
}

func (d *demo) tick() {
	now := time.Now()
	dt := now.Sub(d.at).Seconds()
	d.at = now
	d.clash.DownBps = 250000 + 8500000*wave()
	d.clash.UpBps = d.clash.DownBps * 0.12
	d.clash.DownloadTotal += int64(dt * d.clash.DownBps)
	d.clash.UploadTotal += int64(dt * d.clash.UpBps)
	d.clash.ConnectionsCount = len(d.connections())
}

func (d *demo) connections() []M {
	a := []M{}
	for i, h := range []string{"github.com", "www.youtube.com", "api.telegram.org", "registry.npmjs.org", "www.google.com", "music.apple.com"} {
		id := fmt.Sprintf("conn-%d", i+1)
		if d.closed[id] {
			continue
		}
		a = append(a, M{
			"id": id,
			"metadata": M{
				"network":         "tcp",
				"type":            "HTTPS",
				"host":            h,
				"sourceIP":        "192.168.1.23",
				"destinationPort": "443",
				"sourcePort":      fmt.Sprint(48301 + i),
			},
			"upload":   4521 + i*714,
			"download": 88000 + i*42122,
			"chains":   []string{d.selected["Proxy"], "Proxy"},
			"rule":     "Match",
			"start":    d.at.Add(-time.Duration(i+1) * time.Minute).UTC(),
		})
	}
	return a
}

func (d *demo) measure(n string) int {
	v := d.latency[n]
	if v == 0 {
		v = 40
	}
	v = max(2, v+int(time.Now().UnixNano()%11)-5)
	d.latency[n] = v
	return v
}

func (d *demo) Do(ctx context.Context, q Command) (any, error) {
	n := q.Name
	switch q.Op {
	case "action":
		v, _ := d.Poll(ctx)
		for _, r := range v.(model.Cluster).Resources {
			if r.Node == q.Node && r.Type == q.Kind && fmt.Sprint(r.VMID) == q.VMID {
				d.vm[q.VMID] = map[string]string{
					"start":    "running",
					"resume":   "running",
					"reboot":   "running",
					"stop":     "stopped",
					"shutdown": "stopped",
					"suspend":  "suspended",
				}[str(q.Body["action"])]
				return M{}, nil
			}
		}
		return nil, ErrMissing
	case "dismiss":
		if n != "scrub-01" {
			return nil, ErrMissing
		}
		d.dismissed = true
	case "toggle":
		if !slices.Contains([]string{"ether1", "ether2", "bridge"}, n) {
			return nil, ErrMissing
		}
		d.disabled[n] = yes(q.Body["disabled"])
	case "proxies":
		p := M{}
		for name, ms := range d.latency {
			kind := "Trojan"
			if name == "DIRECT" {
				kind = "Direct"
			}
			p[name] = M{"name": name, "type": kind, "alive": true, "udp": true, "history": []M{{"time": d.at.UTC(), "delay": ms}}}
		}
		for g, a := range d.groups {
			p[g] = M{"name": g, "type": "Selector", "all": a, "now": d.selected[g], "alive": true, "history": []M{}}
		}
		return M{"proxies": p}, nil
	case "select":
		node := str(q.Body["name"])
		if !slices.Contains(d.groups[n], node) {
			return nil, ErrInvalid
		}
		d.selected[n] = node
	case "delay":
		if d.latency[n] == 0 && d.groups[n] == nil {
			return nil, ErrMissing
		}
		return M{"delay_ms": d.measure(n)}, nil
	case "group-delay":
		if d.groups[n] == nil {
			return nil, ErrMissing
		}
		a := M{}
		for _, node := range d.groups[n] {
			a[node] = d.measure(node)
		}
		return M{"delays": a}, nil
	case "connections":
		d.tick()
		return M{
			"connections":   d.connections(),
			"uploadTotal":   d.clash.UploadTotal,
			"downloadTotal": d.clash.DownloadTotal,
			"memory":        d.clash.MemoryBytes,
		}, nil
	case "close":
		found := n == ""
		for _, v := range d.connections() {
			if n == "" || v["id"] == n {
				found = true
				d.closed[str(v["id"])] = true
			}
		}
		if !found {
			return nil, ErrMissing
		}
	case "rules":
		return M{"rules": []M{
			{"type": "DomainSuffix", "payload": "youtube.com", "proxy": "Streaming"},
			{"type": "GeoIP", "payload": "CN", "proxy": "DIRECT"},
			{"type": "Match", "payload": "", "proxy": "Proxy"},
		}}, nil
	case "providers/proxies", "providers/rules":
		k := strings.TrimPrefix(q.Op, "providers/")
		return M{"providers": M{"lab": M{
			"name":        "lab",
			"vehicleType": "HTTP",
			"updatedAt":   d.providers[k],
			"ruleCount":   218,
			"proxies":     []M{{"name": "HK 01"}, {"name": "SG 03"}},
		}}}, nil
	case "update/proxies", "update/rules":
		if n != "lab" {
			return nil, ErrMissing
		}
		d.providers[strings.TrimPrefix(q.Op, "update/")] = time.Now().UTC().Format(time.RFC3339Nano)
	case "config":
		for k, v := range q.Body {
			switch k {
			case "mode":
				d.clash.Mode = str(v)
			case "log-level":
				d.clash.LogLevel = str(v)
			case "ipv6":
				d.clash.Ipv6 = yes(v)
			case "allow-lan":
				d.clash.AllowLan = yes(v)
			case "tun":
				if b := obj(v)["enable"]; b != nil {
					d.clash.TunEnabled = yes(b)
				}
			}
		}
	case "reload", "flush-fakeip", "flush-dns":
	default:
		return nil, ErrInvalid
	}
	return M{}, nil
}

func demoTopology() (*model.Layout, map[string][]model.Preference) {
	return &model.Layout{
			Zones: []model.Zone{{ID: "3f-rack", Name: "三楼机房", SortOrder: 1}, {ID: "2f-rack", Name: "二楼弱电柜", SortOrder: 2}, {ID: "living", Name: "客厅", SortOrder: 3}},
			Placements: []model.Placement{
				{DeviceID: "mikrotik", ZoneID: "3f-rack"},
				{DeviceID: "huawei-sw", ZoneID: "2f-rack", ParentID: "mikrotik", UplinkPort: "10GE1/0/1"},
				{DeviceID: "pve", ZoneID: "3f-rack", ParentID: "huawei-sw", UplinkPort: "10GE1/0/2"},
				{DeviceID: "truenas", ZoneID: "living", ParentID: "huawei-sw", UplinkPort: "10GE1/0/3"},
				{DeviceID: "openwrt", ZoneID: "living", ParentID: "pve", UplinkPort: "wan"},
				{DeviceID: "openclash", ZoneID: "3f-rack", ParentID: "pve", UplinkPort: "eth0"},
			},
		}, map[string][]model.Preference{
			"mikrotik":  {{Name: "ether1", Alias: "WAN1 中国电信", Pinned: true}, {Name: "ether2", Alias: "WAN2 中国联通", Pinned: true}},
			"huawei-sw": {{Name: "10GE1/0/1", Alias: "上联主路由", Pinned: true}, {Name: "10GE1/0/2", Alias: "虚拟化集群", Pinned: true}, {Name: "GE1/0/1", Alias: "客厅 AP", Pinned: true}},
		}
}

func demoSwitch(up int64, w float64) model.Switch {
	sw := model.Switch{SysName: "S5735-Access", SysDescr: "Huawei S5735-L24P4X VRP V200R022", UptimeSec: up}
	for i := 1; i <= 28; i++ {
		p := model.Port{Index: i, Type: "6", SpeedMbps: 1000, Name: fmt.Sprintf("GE1/0/%d", i), Running: i <= 16}
		if i > 24 {
			p.Name = fmt.Sprintf("10GE1/0/%d", i-24)
			p.Alias = []string{"主路由", "PVE", "TrueNAS", "备用"}[i-25]
			p.SpeedMbps = 10000
			p.Running = i < 28
		} else if i <= 8 {
			p.PoeW = 4.5 + float64(i%4)*2 + w
			sw.PoeTotalW += p.PoeW
		}
		if p.Running {
			load := float64(p.SpeedMbps) * float64(i%5+1)
			p.RxBps = load * (90 + 420*w)
			p.TxBps = load * (35 + 120*w)
			p.RxBytes = uint64(up) * uint64(load*280)
			p.TxBytes = uint64(up) * uint64(load*90)
		}
		sw.Interfaces = append(sw.Interfaces, p)
	}
	return sw
}
