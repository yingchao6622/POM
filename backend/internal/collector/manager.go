package collector

import (
	"context"
	"errors"
	"fmt"
	"log"
	"sync"
	"time"

	"pom/internal/alert"
	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

type entry struct {
	op       sync.Mutex
	mu       sync.RWMutex
	adapter  Adapter
	device   model.Device
	snapshot any
	refresh  chan struct{}
}

type Manager struct {
	entries map[string]*entry
	cfg     config.Config
	db      *storage.Store
	alerts  *alert.Engine
	publish func(model.Event)
}

func New(c config.Config, s *storage.Store, a *alert.Engine, publish func(model.Event)) *Manager {
	m := &Manager{cfg: c, db: s, alerts: a, entries: map[string]*entry{}, publish: publish}
	for _, d := range c.Devices {
		var ad Adapter
		if c.Demo {
			ad = newDemo(d.Type)
		} else {
			r := newRemote(d)
			switch d.Type {
			case "pve":
				ad = &pve{r}
			case "truenas":
				ad = &nas{r}
			case "mikrotik":
				ad = &mikrotik{remote: r}
			case "openwrt":
				ad = &wrt{remote: r}
			case "openclash":
				ad = &clash{remote: r}
			}
		}
		en := &entry{adapter: ad, device: model.Device{ID: d.ID, Name: d.Name, Type: d.Type}, refresh: make(chan struct{}, 1)}
		m.entries[d.ID] = en
		if c.Demo {
			m.poll(context.Background(), en)
		}
	}
	return m
}

func (m *Manager) Run(ctx context.Context) {
	var wg sync.WaitGroup
	for id, en := range m.entries {
		if c, ok := en.adapter.(*clash); ok {
			for _, ch := range []string{"traffic", "logs"} {
				wg.Add(1)
				go func() { defer wg.Done(); c.stream(ctx, ch, func(v M) { m.event("logs", id, v) }) }()
			}
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			tick := time.NewTicker(m.cfg.Interval)
			defer tick.Stop()
			var fast <-chan time.Time
			if _, ok := en.adapter.(networkAdapter); ok && m.cfg.Interval > time.Second {
				t := time.NewTicker(time.Second)
				defer t.Stop()
				fast = t.C
			}
			if !m.cfg.Demo {
				m.poll(ctx, en)
			}
			for {
				select {
				case <-ctx.Done():
					return
				case <-fast:
					en.sampleNetwork(ctx)
					continue
				case <-tick.C:
				case <-en.refresh:
				}
				m.poll(ctx, en)
			}
		}()
	}
	t := time.NewTicker(time.Second)
	defer t.Stop()
	for i := 1; ; i++ {
		select {
		case <-ctx.Done():
			wg.Wait()
			return
		case <-t.C:
			m.traffic(i)
			if i%3 == 0 {
				m.event("overview", "", m.Overview())
			}
		}
	}
}

func (m *Manager) event(ch, id string, v any) {
	if m.publish != nil {
		m.publish(model.Event{Channel: ch, DeviceID: id, TS: time.Now().UTC(), Payload: v})
	}
}

func (m *Manager) traffic(i int) {
	for id, en := range m.entries {
		if d, ok := en.adapter.(*demo); ok {
			en.op.Lock()
			v, _ := d.Poll(context.Background())
			en.mu.Lock()
			en.snapshot = v
			en.mu.Unlock()
			if d.kind == "openclash" && i%2 == 0 {
				m.event("logs", id, M{"type": "info", "payload": fmt.Sprintf("[TCP] 192.168.1.23 --> github.com:443 via Proxy[%s]", d.selected["Proxy"])})
			}
			en.op.Unlock()
		}
		en.mu.RLock()
		v, online := en.snapshot, en.device.Online
		en.mu.RUnlock()
		if !online {
			continue
		}
		if c, ok := v.(model.Clash); ok {
			if a, ok := en.adapter.(*clash); ok {
				c.UpBps, c.DownBps = a.rates()
				en.mu.Lock()
				latest := en.snapshot.(model.Clash)
				latest.UpBps, latest.DownBps = c.UpBps, c.DownBps
				en.snapshot = latest
				en.mu.Unlock()
			}
			m.event("traffic", id, M{"up_bps": c.UpBps, "down_bps": c.DownBps})
		} else if hasNetwork(v) {
			vals, _ := metrics(v)
			m.event("traffic", id, M{"rx_bps": vals["net_rx_bps"], "tx_bps": vals["net_tx_bps"]})
		}
	}
}

func hasNetwork(v any) bool {
	switch v.(type) {
	case model.Router, model.Wrt:
		return true
	}
	return false
}

func (m *Manager) poll(parent context.Context, en *entry) {
	en.op.Lock()
	defer en.op.Unlock()
	ctx, cancel := context.WithTimeout(parent, 25*time.Second)
	defer cancel()
	start := time.Now()
	v, err := en.adapter.Poll(ctx)
	if parent.Err() != nil {
		return
	}
	now := time.Now().UTC()
	en.mu.Lock()
	dev := &en.device
	id := dev.ID
	dev.LatencyMS = time.Since(start).Milliseconds()
	dev.Online = err == nil
	if err != nil {
		dev.Error = err.Error()
	} else {
		dev.LastSeen = &now
		dev.Error = ""
		en.snapshot = v
	}
	en.mu.Unlock()
	vals, n := metrics(v)
	if err == nil {
		if e := m.db.Write(id, now, vals); e != nil {
			log.Print(e)
		}
	}
	m.alerts.Evaluate(id, err == nil, vals, n, now)
}

func (m *Manager) Devices() []model.Device {
	out := []model.Device{}
	for _, d := range m.cfg.Devices {
		en := m.entries[d.ID]
		en.mu.RLock()
		out = append(out, en.device)
		en.mu.RUnlock()
	}
	return out
}

func (m *Manager) Overview() M {
	devices := m.Devices()
	online, nodes, vms, lxc := 0, 0, 0, 0
	var up, down float64
	mode := ""
	healthy := true
	for _, d := range devices {
		if d.Online {
			online++
		}
		en := m.entries[d.ID]
		en.mu.RLock()
		v := en.snapshot
		en.mu.RUnlock()
		switch x := v.(type) {
		case model.Cluster:
			nodes += len(x.Nodes)
			for _, r := range x.Resources {
				if r.Type == "lxc" {
					lxc++
				} else {
					vms++
				}
			}
		case model.NAS:
			for _, p := range x.Pools {
				healthy = healthy && p.Healthy && p.Status == "ONLINE"
			}
		case model.Clash:
			if d.Online {
				up += x.UpBps
				down += x.DownBps
				mode = x.Mode
			}
		}
		if d.Type == "truenas" && !d.Online {
			healthy = false
		}
	}
	return M{
		"devices": devices,
		"summary": M{
			"devices_online":     online,
			"devices_total":      len(devices),
			"nodes_total":        nodes,
			"vm_total":           vms,
			"lxc_total":          lxc,
			"alerts_count":       m.alerts.Count(),
			"openclash_up_bps":   up,
			"openclash_down_bps": down,
			"openclash_mode":     mode,
			"truenas_healthy":    healthy,
		},
	}
}

func (m *Manager) Execute(ctx context.Context, id, kind string, q Command) (any, error) {
	en := m.entries[id]
	if en == nil || en.device.Type != kind {
		return nil, ErrMissing
	}
	if q.Op == "status" {
		en.mu.RLock()
		defer en.mu.RUnlock()
		if !en.device.Online {
			return nil, errors.New("device offline")
		}
		return en.snapshot, nil
	}
	en.op.Lock()
	defer en.op.Unlock()
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	v, e := en.adapter.Do(ctx, q)
	if e == nil {
		if m.cfg.Demo {
			x, _ := en.adapter.Poll(ctx)
			if q.Op == "dismiss" {
				vals, n := metrics(x)
				m.alerts.Evaluate(id, true, vals, n, time.Now())
			}
			en.mu.Lock()
			en.snapshot = x
			en.mu.Unlock()
		} else {
			switch q.Op {
			case "config", "action", "dismiss", "toggle", "close", "reload", "select":
				select {
				case en.refresh <- struct{}{}:
				default:
				}
			}
		}
	}
	return v, e
}

type networkAdapter interface {
	interfaces(context.Context) ([]model.Interface, error)
}

// Refresh counters independently of the slower inventory and storage cycle.
func (en *entry) sampleNetwork(parent context.Context) {
	if !en.op.TryLock() {
		return
	}
	defer en.op.Unlock()
	en.mu.RLock()
	d := en.device
	en.mu.RUnlock()
	if !d.Online || d.LastSeen == nil || time.Since(*d.LastSeen) < 500*time.Millisecond {
		return
	}
	ctx, cancel := context.WithTimeout(parent, 900*time.Millisecond)
	defer cancel()
	list, e := en.adapter.(networkAdapter).interfaces(ctx)
	if e != nil {
		return
	}
	en.mu.Lock()
	defer en.mu.Unlock()
	switch v := en.snapshot.(type) {
	case model.Router:
		v.Interfaces = list
		en.snapshot = v
	case model.Wrt:
		v.Interfaces = list
		en.snapshot = v
	}
}
