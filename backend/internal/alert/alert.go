package alert

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"sync"
	"time"

	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

type Engine struct {
	mu     sync.Mutex
	cfg    config.Alerting
	db     *storage.Store
	active map[string]map[string]time.Time
	queue  chan model.Alert
}

func New(c config.Alerting, s *storage.Store) *Engine {
	return &Engine{cfg: c, db: s, active: map[string]map[string]time.Time{}, queue: make(chan model.Alert, 128)}
}

func (a *Engine) Count() int {
	a.mu.Lock()
	defer a.mu.Unlock()
	n := 0
	for _, m := range a.active {
		n += len(m)
	}
	return n
}

func (a *Engine) Evaluate(id string, online bool, m map[string]float64, nas *model.NAS, now time.Time) {
	a.mu.Lock()
	defer a.mu.Unlock()
	prev := a.active[id]
	if prev == nil {
		prev = map[string]time.Time{}
		a.active[id] = prev
	}
	issues := map[string]string{}
	if !online {
		issues["offline"] = "设备离线"
	} else {
		for k, t := range map[string]float64{"cpu_pct": a.cfg.CPU, "mem_pct": a.cfg.Memory, "disk_pct": a.cfg.Disk} {
			if v, ok := m[k]; ok && t > 0 && v >= t {
				issues[k] = fmt.Sprintf("%s %.1f%% ≥ %.1f%%", k, v, t)
			}
		}
		if nas != nil {
			for _, p := range nas.Pools {
				if !p.Healthy || p.Status != "ONLINE" {
					issues["zfs."+p.Name] = p.Name + " " + p.Status
				}
			}
			for _, v := range nas.Alerts {
				if !v.Dismissed {
					issues["nas."+v.UUID] = v.Level + " " + v.Formatted
				}
			}
		}
	}
	emit := func(k, level, msg string) bool {
		v := model.Alert{DeviceID: id, Rule: k, Level: level, Message: msg, Timestamp: now.UTC()}
		if e := a.db.Save(v); e != nil {
			log.Print(e)
			return false
		}
		if len(a.cfg.Channels) > 0 {
			select {
			case a.queue <- v:
			default:
				log.Print("notification queue full")
			}
		}
		return true
	}
	for k, msg := range issues {
		if last, ok := prev[k]; (!ok || now.Sub(last) >= a.cfg.Cooldown) && emit(k, "warning", msg) {
			prev[k] = now
		}
	}
	if online {
		for k := range prev {
			if _, ok := issues[k]; !ok && emit(k, "recovery", k+" 已恢复") {
				delete(prev, k)
			}
		}
	}
}

func (a *Engine) Run(ctx context.Context) {
	for {
		select {
		case <-ctx.Done():
			return
		case v := <-a.queue:
			if e := a.send(ctx, v); e != nil {
				log.Print(e)
			}
		}
	}
}

func (a *Engine) SendTest(ctx context.Context) error {
	if len(a.cfg.Channels) == 0 {
		return errors.New("no notification channels configured")
	}
	return a.send(ctx, model.Alert{DeviceID: "POM", Rule: "test", Message: "测试通知", Level: "info", Timestamp: time.Now().UTC()})
}

var client = &http.Client{Timeout: 8 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

func (a *Engine) send(ctx context.Context, v model.Alert) error {
	var errs []error
	for _, c := range a.cfg.Channels {
		u := c.URL
		title := "POM " + v.DeviceID + " " + v.Level
		var payload any = v
		ct := "application/json"
		switch c.Type {
		case "bark":
			payload = model.Map{"title": title, "body": v.Message, "device_key": c.Token}
		case "telegram":
			u = "https://api.telegram.org/bot" + c.Token + "/sendMessage"
			payload = model.Map{"chat_id": c.ChatID, "text": title + "\n" + v.Message}
		case "ntfy":
			ct = "text/plain; charset=utf-8"
		case "webhook":
		default:
			errs = append(errs, errors.New("unknown channel"))
			continue
		}
		b, e := json.Marshal(payload)
		if e != nil {
			return e
		}
		if c.Type == "ntfy" {
			b = []byte(title + "\n" + v.Message)
		}
		req, e := http.NewRequestWithContext(ctx, "POST", u, bytes.NewReader(b))
		if e == nil {
			req.Header.Set("Content-Type", ct)
			if c.Token != "" && (c.Type == "ntfy" || c.Type == "webhook") {
				req.Header.Set("Authorization", "Bearer "+c.Token)
			}
			res, err := client.Do(req)
			if err == nil {
				res.Body.Close()
				if res.StatusCode/100 == 2 {
					continue
				}
			}
		}
		errs = append(errs, fmt.Errorf("%s notification failed", c.Type))
	}
	return errors.Join(errs...)
}

func (a *Engine) Forget(id string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	delete(a.active, id)
}
