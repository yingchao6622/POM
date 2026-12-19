package collector

import (
	"context"
	"errors"
	"fmt"
	"log"
	"time"

	"pom/internal/model"
)

type wrt struct {
	*remote
	session string
	old     map[string]model.Interface
	at      time.Time
}

func (w *wrt) call(ctx context.Context, service, method string, args M) (M, error) {
	for attempt := 0; attempt < 2; attempt++ {
		if w.session == "" && service != "session" {
			v, e := w.call(ctx, "session", "login", M{"username": w.Username, "password": w.Password})
			if e != nil {
				return nil, e
			}
			w.session = str(v["ubus_rpc_session"])
			if w.session == "" {
				return nil, errors.New("ubus login failed")
			}
		}
		sid := w.session
		if service == "session" {
			sid = "00000000000000000000000000000000"
		}
		v, e := w.request(ctx, "POST", "/ubus", M{"jsonrpc": "2.0", "id": 1, "method": "call", "params": []any{sid, service, method, args}})
		if e != nil {
			w.session = ""
			return nil, e
		}
		if rpcErr := obj(obj(v)["error"]); rpcErr != nil {
			code := integer(rpcErr["code"])
			msg := str(rpcErr["message"])
			w.session = ""
			return nil, fmt.Errorf("ubus call failed: %s.%s (rpc code=%d: %s)", service, method, code, msg)
		}
		a := arr(obj(v)["result"])
		if len(a) > 1 && integer(a[0]) == 0 && obj(a[1]) != nil {
			return obj(a[1]), nil
		}
		if len(a) > 0 && integer(a[0]) != 0 {
			code := integer(a[0])
			w.session = ""
			if service == "session" || code != 6 {
				return nil, fmt.Errorf("ubus call failed: %s.%s (code=%d)", service, method, code)
			}
			// code=6 can be expired session or missing rpcd ACL; retry once after relogin
			if attempt == 1 {
				return nil, fmt.Errorf("ubus call failed: %s.%s (code=6: permission denied, check /usr/share/rpcd/acl.d)", service, method)
			}
			continue
		}
		w.session = ""
		if service == "session" {
			break
		}
	}
	return nil, errors.New("ubus call failed: " + service + "." + method)
}

func (w *wrt) Poll(ctx context.Context) (any, error) {
	b, e := w.call(ctx, "system", "board", M{})
	if e != nil {
		return nil, e
	}
	s, e := w.call(ctx, "system", "info", M{})
	if e != nil {
		return nil, e
	}
	m := obj(s["memory"])
	t := model.Wrt{
		Hostname:   str(b["hostname"]),
		Model:      str(b["model"]),
		Release:    str(obj(b["release"])["description"]),
		UptimeSec:  integer(s["uptime"]),
		MemTotal:   integer(m["total"]),
		TempC:      num(s["temp_c"]),
		Interfaces: []model.Interface{},
		Load:       []float64{},
	}
	free := m["available"]
	if free == nil {
		free = m["free"]
	}
	t.MemUsed = t.MemTotal - integer(free)
	for _, l := range arr(s["load"]) {
		t.Load = append(t.Load, num(l)/65536)
	}
	ifaces, ie := w.interfaces(ctx)
	if ie != nil {
		log.Printf("openwrt %s interfaces skipped: %v", w.ID, ie)
	} else {
		t.Interfaces = ifaces
	}
	return t, nil
}

func (w *wrt) interfaces(ctx context.Context) ([]model.Interface, error) {
	list := []model.Interface{}
	d, e := w.call(ctx, "network.device", "status", M{})
	if e != nil {
		// Fallback to luci-rpc which is normally permitted for root without extra ACL files.
		d, e = w.call(ctx, "luci-rpc", "getNetworkDevices", M{})
		if e != nil {
			return nil, e
		}
	}
	now := time.Now()
	dt := now.Sub(w.at).Seconds()
	next := map[string]model.Interface{}
	for name, v := range d {
		x := obj(v)
		stats := obj(x["statistics"])
		if stats == nil {
			stats = obj(x["stats"])
		}
		if stats == nil {
			continue
		}
		i := model.Interface{
			Name:    name,
			Type:    str(x["type"]),
			Running: yes(x["up"]),
			RxBytes: integer(stats["rx_bytes"]),
			TxBytes: integer(stats["tx_bytes"]),
		}
		if p, ok := w.old[name]; ok {
			i.RxBps = rate(i.RxBytes, p.RxBytes, dt)
			i.TxBps = rate(i.TxBytes, p.TxBytes, dt)
		}
		next[name] = i
		list = append(list, i)
	}
	w.old = next
	w.at = now
	return list, nil
}
