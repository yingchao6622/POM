package collector

import (
	"context"
	"errors"
	"strings"
	"time"

	"pom/internal/model"
)

type mikrotik struct {
	*remote
	at  time.Time
	old map[string]model.Interface
	ids map[string]string
}

func (r *mikrotik) Poll(ctx context.Context) (any, error) {
	v, e := r.get(ctx, "/rest/system/resource")
	if e != nil {
		return nil, e
	}
	x := first(v)
	v, e = r.get(ctx, "/rest/system/identity")
	if e != nil {
		return nil, e
	}
	t := model.Router{
		Identity:   str(first(v)["name"]),
		BoardName:  str(x["board-name"]),
		Version:    str(x["version"]),
		Uptime:     str(x["uptime"]),
		CPULoad:    num(x["cpu-load"]),
		MemTotal:   integer(x["total-memory"]),
		Interfaces: []model.Interface{},
		DHCPLeases: []M{},
	}
	t.MemUsed = t.MemTotal - integer(x["free-memory"])
	if x == nil {
		return nil, errors.New("missing RouterOS resource")
	}
	t.Interfaces, e = r.interfaces(ctx)
	if e != nil {
		return nil, e
	}
	v, e = r.get(ctx, "/rest/ip/dhcp-server/lease")
	if e != nil {
		return nil, e
	}
	for _, a := range arr(v) {
		t.DHCPLeases = append(t.DHCPLeases, obj(a))
	}
	v, _ = r.get(ctx, "/rest/system/health")
	for _, a := range arr(v) {
		m := obj(a)
		if strings.Contains(str(m["name"]), "temperature") {
			t.TempC = num(m["value"])
			break
		}
	}
	return t, nil
}

func first(v any) M {
	if a := arr(v); len(a) > 0 {
		return obj(a[0])
	}
	return obj(v)
}

func (r *mikrotik) Do(ctx context.Context, c Command) (any, error) {
	id := r.ids[c.Name]
	if id == "" {
		id = c.Name
	}
	return r.request(ctx, "PATCH", "/rest/interface/"+esc(id), M{"disabled": str(c.Body["disabled"])})
}

func (r *mikrotik) interfaces(ctx context.Context) ([]model.Interface, error) {
	list := []model.Interface{}
	v, e := r.get(ctx, "/rest/interface")
	if e != nil {
		return nil, e
	}
	if arr(v) == nil {
		return nil, errors.New("invalid RouterOS response")
	}
	now := time.Now()
	dt := now.Sub(r.at).Seconds()
	next := map[string]model.Interface{}
	r.ids = map[string]string{}
	for _, a := range arr(v) {
		m := obj(a)
		i := model.Interface{
			Name:      str(m["name"]),
			Type:      str(m["type"]),
			Running:   yes(m["running"]),
			Disabled:  yes(m["disabled"]),
			RxBytes:   integer(m["rx-byte"]),
			TxBytes:   integer(m["tx-byte"]),
			LinkDowns: integer(m["link-downs"]),
		}
		if prev, ok := r.old[i.Name]; ok {
			i.RxBps = rate(i.RxBytes, prev.RxBytes, dt)
			i.TxBps = rate(i.TxBytes, prev.TxBytes, dt)
		}
		next[i.Name] = i
		r.ids[i.Name] = str(m[".id"])
		list = append(list, i)
	}
	r.old = next
	r.at = now
	return list, nil
}
