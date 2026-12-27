package collector

import (
	"cmp"
	"fmt"
	"maps"
	"slices"
	"strings"
	"time"

	"pom/internal/model"
)

func (m *Manager) SaveLayout(l model.Layout) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if l.Zones == nil || l.Placements == nil {
		return ValidationError("zones and placements are required")
	}
	zones := map[string]bool{}
	for _, z := range l.Zones {
		switch {
		case strings.TrimSpace(z.ID) == "":
			return ValidationError("zone id is required")
		case strings.TrimSpace(z.Name) == "":
			return ValidationError("zone name is required")
		case zones[z.ID]:
			return ValidationError("duplicate zone id")
		}
		zones[z.ID] = true
	}
	ids := map[string]bool{}
	for _, d := range m.cfg.Devices {
		ids[d.ID] = true
	}
	parents := map[string]string{}
	for _, p := range l.Placements {
		_, dup := parents[p.DeviceID]
		switch {
		case dup:
			return ValidationError("duplicate device id")
		case !ids[p.DeviceID]:
			return ValidationError("unknown device id")
		case p.ZoneID != "" && !zones[p.ZoneID]:
			return ValidationError("unknown zone id")
		case p.ParentID != "" && !ids[p.ParentID]:
			return ValidationError("unknown parent id")
		}
		parents[p.DeviceID] = p.ParentID
	}
	// 标记每条路径的起点，遇到同一路径上的节点即成环。
	seen := map[string]string{}
	for start := range parents {
		for id := start; id != ""; id = parents[id] {
			if seen[id] == start {
				return ValidationError("cycle detected")
			}
			if seen[id] != "" {
				break
			}
			seen[id] = start
		}
	}
	if m.cfg.Demo {
		slices.SortStableFunc(l.Zones, func(a, b model.Zone) int { return cmp.Compare(a.SortOrder, b.SortOrder) })
		if err := m.db.SaveDemoTopology(&l, m.demoPrefs); err != nil {
			return err
		}
		m.demoLayout = &l
		return nil
	}
	return m.db.SaveLayout(l)
}

func (m *Manager) Preferences(id string, update []model.Preference) (M, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.entries[id] == nil && m.index(id) < 0 {
		return nil, ErrMissing
	}
	if update != nil {
		seen := map[string]bool{}
		for _, p := range update {
			if strings.TrimSpace(p.Name) == "" {
				return nil, ValidationError("interface name is required")
			}
			if seen[p.Name] {
				return nil, ValidationError("duplicate interface name")
			}
			seen[p.Name] = true
		}
		if m.cfg.Demo {
			next := maps.Clone(m.demoPrefs)
			next[id] = update
			if err := m.db.SaveDemoTopology(m.demoLayout, next); err != nil {
				return nil, err
			}
			m.demoPrefs = next
		} else if err := m.db.SavePreferences(id, update); err != nil {
			return nil, err
		}
	} else {
		prefs := m.demoPrefs
		if !m.cfg.Demo {
			var err error
			prefs, err = m.db.Preferences(id)
			if err != nil {
				return nil, err
			}
		}
		update = prefs[id]
	}
	if update == nil {
		update = []model.Preference{}
	}
	return M{"device_id": id, "prefs": update}, nil
}

type trafficSummary struct {
	Model  string  `json:"model"`
	Uptime int64   `json:"uptime_sec"`
	Rx     float64 `json:"rx_bps"`
	Tx     float64 `json:"tx_bps"`
	In     uint64  `json:"rx_bytes"`
	Out    uint64  `json:"tx_bytes"`
	Power  float64 `json:"poe_w"`
	Pinned []M     `json:"pinned_interfaces"`
	ports  []model.Port
}
type topologyNode struct {
	trafficSummary
	ID     string `json:"id"`
	Name   string `json:"name"`
	Type   string `json:"type"`
	Zone   string `json:"zone_id"`
	Parent string `json:"parent_id"`
	Uplink string `json:"uplink_port"`
	Online bool   `json:"online"`
}

func routerSeconds(raw string) int64 {
	var seconds int64
	for _, unit := range []struct {
		suffix string
		factor int64
	}{{"w", 604800}, {"d", 86400}} {
		if n, rest, ok := strings.Cut(raw, unit.suffix); ok {
			seconds += integer(n) * unit.factor
			raw = rest
		}
	}
	var h, m, s int64
	if _, err := fmt.Sscanf(raw, "%d:%d:%d", &h, &m, &s); err == nil {
		return seconds + h*3600 + m*60 + s
	}
	d, _ := time.ParseDuration(raw)
	return seconds + int64(d.Seconds())
}

func summarize(d model.Device, v any, prefs []model.Preference) trafficSummary {
	t := trafficSummary{Model: d.Name, Pinned: []M{}}
	var interfaces []model.Interface
	var isSwitch bool
	switch x := v.(type) {
	case model.Switch:
		isSwitch = true
		t.Model, t.Uptime, t.Power, t.ports = x.SysDescr, x.UptimeSec, x.PoeTotalW, x.Interfaces
	case model.Router:
		t.Model, t.Uptime, interfaces = x.BoardName, routerSeconds(x.Uptime), x.Interfaces
	case model.Wrt:
		t.Model, t.Uptime, interfaces = x.Model, x.UptimeSec, x.Interfaces
	case model.NAS:
		t.Model, t.Uptime = x.Version, x.UptimeSec
	case model.Cluster:
		t.Model = "Proxmox VE"
		for _, n := range x.Nodes {
			t.Uptime = max(t.Uptime, n.Uptime)
		}
		for _, r := range x.Resources {
			t.In += uint64(max(0, r.NetIn))
			t.Out += uint64(max(0, r.NetOut))
		}
	case model.Clash:
		t.Model = "Mihomo"
		t.Rx, t.Tx = x.DownBps, x.UpBps
		t.In, t.Out = uint64(max(0, x.DownloadTotal)), uint64(max(0, x.UploadTotal))
	}
	for _, p := range interfaces {
		t.ports = append(t.ports, model.Port{Name: p.Name, Running: p.Running, RxBps: p.RxBps, TxBps: p.TxBps, RxBytes: uint64(max(0, p.RxBytes)), TxBytes: uint64(max(0, p.TxBytes))})
	}
	byName := map[string]model.Port{}
	for _, p := range t.ports {
		if !isSwitch || !virtualSwitchPort(p) {
			t.In += p.RxBytes
			t.Out += p.TxBytes
			t.Rx += p.RxBps
			t.Tx += p.TxBps
		}
		if !d.Online {
			p.Running = false
			p.RxBps = 0
			p.TxBps = 0
		}
		byName[p.Name] = p
	}
	if !d.Online {
		t.Rx, t.Tx, t.Power = 0, 0, 0
	}
	for _, pref := range prefs {
		if p, ok := byName[pref.Name]; ok && pref.Pinned && !pref.Hidden {
			t.Pinned = append(t.Pinned, M{"name": p.Name, "alias": cmp.Or(pref.Alias, p.Alias), "running": p.Running, "rx_bps": p.RxBps, "tx_bps": p.TxBps, "latency_ms": d.LatencyMS})
		}
	}
	return t
}

func (m *Manager) Topology() (M, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	l, prefs := m.demoLayout, m.demoPrefs
	if !m.cfg.Demo {
		saved, err := m.db.Layout()
		if err != nil {
			return nil, err
		}
		l = &saved
		prefs, err = m.db.Preferences("")
		if err != nil {
			return nil, err
		}
	}
	placements := map[string]model.Placement{}
	for _, p := range l.Placements {
		placements[p.DeviceID] = p
	}
	nodes := []topologyNode{}
	byID := map[string]topologyNode{}
	for _, d := range m.devices() {
		en := m.entries[d.ID]
		en.mu.RLock()
		snapshot := en.snapshot
		en.mu.RUnlock()
		p := placements[d.ID]
		n := topologyNode{summarize(d, snapshot, prefs[d.ID]), d.ID, d.Name, d.Type, p.ZoneID, p.ParentID, p.UplinkPort, d.Online}
		nodes = append(nodes, n)
		byID[d.ID] = n
	}
	links := []M{}
	for i := range nodes {
		n := &nodes[i]
		parent, ok := byID[n.Parent]
		if !ok {
			continue
		}
		rx, tx, online := n.Rx, n.Tx, n.Online && parent.Online
		// 优先匹配下游设备的上联口，其次使用父设备对应端口的反向流量。
		find := func(p model.Port) bool { return p.Name == n.Uplink }
		if i := slices.IndexFunc(n.ports, find); i >= 0 {
			port := n.ports[i]
			rx, tx, online = port.RxBps, port.TxBps, online && port.Running
		} else if i := slices.IndexFunc(parent.ports, find); i >= 0 {
			port := parent.ports[i]
			rx, tx, online = port.TxBps, port.RxBps, online && port.Running
			// NAS 和 PVE 快照没有网卡速率，可从直连交换机获取。
			if online && (n.Type == "truenas" || n.Type == "pve") {
				n.Rx, n.Tx = rx, tx
				if n.Type == "truenas" {
					n.In, n.Out = port.TxBytes, port.RxBytes
				}
			}
		}
		if !online {
			rx, tx = 0, 0
		}
		links = append(links, M{"from_id": n.Parent, "to_id": n.ID, "port": n.Uplink, "rx_bps": rx, "tx_bps": tx, "online": online})
	}
	return M{"zones": l.Zones, "nodes": nodes, "links": links}, nil
}
