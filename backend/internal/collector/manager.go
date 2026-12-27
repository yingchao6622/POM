package collector

import (
	"context"
	"errors"
	"fmt"
	"log"
	"slices"
	"sync"
	"time"

	"pom/internal/alert"
	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

type entry struct {
	cancel   context.CancelFunc
	wg       sync.WaitGroup
	retired  bool
	op       sync.Mutex
	mu       sync.RWMutex
	adapter  Adapter
	device   model.Device
	snapshot any
	refresh  chan struct{}
}

type Manager struct {
	mu         sync.RWMutex
	ctx        context.Context
	entries    map[string]*entry
	cfg        config.Config
	db         *storage.Store
	alerts     *alert.Engine
	publish    func(model.Event)
	demoLayout *model.Layout
	demoPrefs  map[string][]model.Preference
}

func New(c config.Config, s *storage.Store, a *alert.Engine, publish func(model.Event)) (*Manager, error) {
	if !c.Demo || c.AutoDemo {
		seed := c.Devices
		if c.AutoDemo {
			seed = nil
		}
		devices, err := s.LoadDevices(seed)
		if err != nil {
			return nil, err
		}
		if len(devices) > 0 || !c.Demo {
			c.Demo = false
			c.Devices = devices
		}
	}
	m := &Manager{cfg: c, db: s, alerts: a, entries: map[string]*entry{}, publish: publish}
	if c.Demo {
		m.demoLayout, m.demoPrefs = demoTopology()
		if err := s.LoadDemoTopology(m.demoLayout, &m.demoPrefs); err != nil {
			return nil, err
		}
	}
	for _, d := range c.Devices {
		m.install(d)
	}
	return m, nil
}

func (m *Manager) Demo() bool {
	m.mu.RLock()
	defer m.mu.RUnlock()
	return m.cfg.Demo
}

func makeEntry(d config.Device, simulated bool) *entry {
	var ad Adapter
	if simulated {
		ad = newDemo(d.Type)
	} else if d.Type == "snmp" {
		ad = &snmpAdapter{device: d}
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
	return &entry{
		adapter: ad,
		device:  model.Device{ID: d.ID, Name: d.Name, Type: d.Type},
		refresh: make(chan struct{}, 1),
	}
}

func (m *Manager) install(d config.Device) {
	if !d.IsEnabled() {
		return
	}
	en := makeEntry(d, m.cfg.Demo)
	m.entries[d.ID] = en
	if m.cfg.Demo {
		m.poll(context.Background(), en)
	}
	if m.ctx != nil {
		m.start(d.ID, en)
	}
}

func (m *Manager) remove(id string) {
	en := m.entries[id]
	if en == nil {
		return
	}
	if en.cancel != nil {
		en.cancel()
		en.wg.Wait()
	}
	en.op.Lock()
	en.retired = true
	en.op.Unlock()
	delete(m.entries, id)
	m.alerts.Forget(id)
}

func (m *Manager) start(id string, en *entry) {
	ctx, cancel := context.WithCancel(m.ctx)
	en.cancel = cancel
	if c, ok := en.adapter.(*clash); ok {
		for _, ch := range []string{"traffic", "logs"} {
			en.wg.Add(1)
			go func() { defer en.wg.Done(); c.stream(ctx, ch, func(v M) { m.event("logs", id, v) }) }()
		}
	}
	en.wg.Add(1)
	go func() {
		defer en.wg.Done()
		tick := time.NewTicker(m.cfg.Interval)
		defer tick.Stop()
		var fast <-chan time.Time
		if _, ok := en.adapter.(networkAdapter); ok && m.cfg.Interval > time.Second {
			t := time.NewTicker(time.Second)
			defer t.Stop()
			fast = t.C
		}
		if _, simulated := en.adapter.(*demo); !simulated {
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

func (m *Manager) Run(ctx context.Context) {
	m.mu.Lock()
	m.ctx = ctx
	for id, en := range m.entries {
		m.start(id, en)
	}
	m.mu.Unlock()
	t := time.NewTicker(time.Second)
	defer t.Stop()
	for i := 1; ; i++ {
		select {
		case <-ctx.Done():
			m.mu.Lock()
			m.ctx = nil
			for _, en := range m.entries {
				en.wg.Wait()
			}
			m.mu.Unlock()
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
	m.mu.RLock()
	defer m.mu.RUnlock()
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
	case model.Router, model.Wrt, model.Switch:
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
	m.mu.RLock()
	defer m.mu.RUnlock()
	return m.devices()
}

func (m *Manager) devices() []model.Device {
	out := []model.Device{}
	for _, d := range m.cfg.Devices {
		en := m.entries[d.ID]
		if en == nil {
			continue
		}
		en.mu.RLock()
		out = append(out, en.device)
		en.mu.RUnlock()
	}
	return out
}

func (m *Manager) Overview() M {
	m.mu.RLock()
	defer m.mu.RUnlock()
	devices := m.devices()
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
	m.mu.RLock()
	en := m.entries[id]
	m.mu.RUnlock()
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
	if en.retired {
		return nil, ErrMissing
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	v, e := en.adapter.Do(ctx, q)
	if e == nil {
		if _, simulated := en.adapter.(*demo); simulated {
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

// ValidationError 只携带可公开的校验提示。
type ValidationError string

func (e ValidationError) Error() string { return string(e) }
func (e ValidationError) Unwrap() error { return ErrInvalid }

var ErrDuplicate = errors.New("duplicate device id")
var ErrDemo = errors.New("set POM_DEMO=false to manage devices")

func publicDevice(d config.Device) M {
	out := M{"id": d.ID, "name": d.Name, "type": d.Type, "url": d.URL, "username": d.Username,
		"enabled": d.IsEnabled(), "insecure_skip_verify": d.Insecure,
		"has_password": d.Password != "", "has_token": d.Token != "", "has_api_key": d.APIKey != ""}
	if d.Type == "snmp" {
		a := d.SNMP
		out["snmp"] = M{"version": a.Version, "username": a.Username, "auth_proto": a.AuthProto, "priv_proto": a.PrivProto, "has_community": a.Community != "", "has_auth_pass": a.AuthPass != "", "has_priv_pass": a.PrivPass != ""}
	}
	return out
}

func (m *Manager) ListDevicesConfig() []M {
	m.mu.RLock()
	defer m.mu.RUnlock()
	out := []M{}
	if !m.cfg.Demo {
		for _, d := range m.cfg.Devices {
			out = append(out, publicDevice(d))
		}
	}
	return out
}

func (m *Manager) index(id string) int {
	if m.cfg.Demo {
		return -1
	}
	return slices.IndexFunc(m.cfg.Devices, func(d config.Device) bool { return d.ID == id })
}

// An empty path ID creates a device. Updates retain all omitted credentials.
func (m *Manager) UpsertDevice(id string, d config.Device) (M, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.cfg.Demo && !m.cfg.AutoDemo {
		return nil, ErrDemo
	}
	i := m.index(id)
	if id == "" {
		if m.index(d.ID) >= 0 {
			return nil, ErrDuplicate
		}
	} else {
		if i < 0 {
			return nil, ErrMissing
		}
		if d.ID != "" && d.ID != id {
			return nil, ValidationError("device id does not match path")
		}
		d.ID = id
		old := m.cfg.Devices[i]
		if old.Type == "snmp" && d.Type == "snmp" {
			if d.SNMP == (config.SNMP{}) {
				d.SNMP = old.SNMP
				if d.Username != "" {
					d.SNMP.Username = d.Username
				}
			}
			if d.SNMP.Community == "" {
				d.SNMP.Community = old.SNMP.Community
			}
			if d.SNMP.AuthPass == "" {
				d.SNMP.AuthPass = old.SNMP.AuthPass
			}
			if d.SNMP.PrivPass == "" {
				d.SNMP.PrivPass = old.SNMP.PrivPass
			}
		}
		if d.Password == "" {
			d.Password = old.Password
		}
		if d.Token == "" {
			d.Token = old.Token
		}
		if d.APIKey == "" {
			d.APIKey = old.APIKey
		}
		if d.Enabled == nil {
			d.Enabled = old.Enabled
		}
	}
	if err := d.Validate(); err != nil {
		return nil, ValidationError(err.Error())
	}
	if err := m.db.SaveDevice(d); err != nil {
		return nil, err
	}
	if m.cfg.Demo {
		for key := range m.entries {
			m.remove(key)
		}
		m.cfg.Devices = nil
		m.cfg.Demo = false
		log.Print("first device added, demo=false")
	}
	if i >= 0 {
		m.remove(id)
		m.cfg.Devices[i] = d
	} else {
		m.cfg.Devices = append(m.cfg.Devices, d)
	}
	m.install(d)
	return publicDevice(d), nil
}

func (m *Manager) DeleteDevice(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	i := m.index(id)
	if i < 0 {
		return ErrMissing
	}
	if err := m.db.DeleteDevice(id); err != nil {
		return err
	}
	m.remove(id)
	m.cfg.Devices = slices.Delete(m.cfg.Devices, i, i+1)
	return nil
}

func (m *Manager) TestDevice(parent context.Context, id string) (M, error) {
	m.mu.RLock()
	i := m.index(id)
	if i < 0 {
		m.mu.RUnlock()
		return nil, ErrMissing
	}
	d := m.cfg.Devices[i]
	m.mu.RUnlock()
	ctx, cancel := context.WithTimeout(parent, 25*time.Second)
	defer cancel()
	start := time.Now()
	_, err := makeEntry(d, false).adapter.Poll(ctx)
	message := ""
	if err != nil {
		message = err.Error()
	}
	return M{"online": err == nil, "latency_ms": time.Since(start).Milliseconds(), "error": message}, nil
}
