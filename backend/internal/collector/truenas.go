package collector

import (
	"context"
	"errors"
	"time"

	"github.com/gorilla/websocket"

	"pom/internal/model"
)

type methodError string

func (e methodError) Error() string { return "TrueNAS RPC failed: " + string(e) }

type nas struct{ *remote }

type rpc struct {
	conn *websocket.Conn
	id   int
}

func (r *rpc) call(method string, args ...any) (any, error) {
	r.id++
	if args == nil {
		args = []any{}
	}
	if e := r.conn.WriteJSON(M{"jsonrpc": "2.0", "id": r.id, "method": method, "params": args}); e != nil {
		return nil, e
	}
	for {
		var m M
		if e := r.conn.ReadJSON(&m); e != nil {
			return nil, e
		}
		if integer(m["id"]) != int64(r.id) {
			continue
		}
		if m["error"] != nil {
			return nil, methodError(method)
		}
		return m["result"], nil
	}
}

func (n *nas) connect(ctx context.Context) *rpc {
	for _, path := range []string{"/api/current", "/websocket"} {
		c, e := n.ws(ctx, path)
		if e != nil {
			continue
		}
		context.AfterFunc(ctx, func() { c.Close() })
		c.SetReadDeadline(time.Now().Add(3 * time.Second))
		c.SetWriteDeadline(time.Now().Add(10 * time.Second))
		r := &rpc{conn: c}
		var v any
		if n.Username != "" {
			v, e = r.call("auth.login_ex", M{"mechanism": "API_KEY_PLAIN", "username": n.Username, "api_key": n.APIKey})
			v = obj(v)["response_type"] == "SUCCESS"
		} else {
			v, e = r.call("auth.login_with_api_key", n.APIKey)
		}
		if e == nil && yes(v) {
			c.SetReadDeadline(time.Now().Add(9 * time.Second))
			return r
		}
		c.Close()
	}
	return nil
}

func (n *nas) Do(ctx context.Context, c Command) (any, error) {
	if r := n.connect(ctx); r != nil {
		defer r.conn.Close()
		v, e := r.call("alert.dismiss", c.Name)
		if e == nil {
			return v, nil
		}
		// Only retry explicit RPC errors. A lost response may follow a successful dismissal.
		var rpcErr methodError
		if !errors.As(e, &rpcErr) {
			return nil, e
		}
	}
	return n.request(ctx, "POST", "/api/v2.0/alert/dismiss", c.Name)
}

func (n *nas) Poll(ctx context.Context) (any, error) {
	var data [4]any
	r := n.connect(ctx)
	if r != nil {
		defer r.conn.Close()
		for i, k := range []string{"system.info", "pool.query", "disk.query", "alert.list"} {
			v, e := r.call(k)
			if e != nil {
				r = nil
				break
			}
			data[i] = v
		}
	}
	if r == nil {
		for i, k := range []string{"system/info", "pool", "disk", "alert/list"} {
			v, e := n.get(ctx, "/api/v2.0/"+k)
			if e != nil {
				return nil, e
			}
			data[i] = v
		}
	}
	x := obj(data[0])
	if x == nil || arr(data[1]) == nil || arr(data[2]) == nil || arr(data[3]) == nil {
		return nil, errors.New("invalid TrueNAS response")
	}
	t := model.NAS{
		Hostname:  str(x["hostname"]),
		Version:   str(x["version"]),
		UptimeSec: integer(x["uptime_seconds"]),
		CPUPct:    num(x["cpu_pct"]),
		MemTotal:  integer(x["physmem"]),
		MemUsed:   integer(x["mem_used"]),
		Pools:     []model.Pool{},
		Disks:     []model.Disk{},
		Alerts:    []model.NASAlert{},
	}
	if r != nil {
		r.realtime(&t)
	}
	for _, v := range arr(data[1]) {
		m := obj(v)
		p := model.Pool{
			Name:       str(m["name"]),
			Status:     str(m["status"]),
			Healthy:    yes(m["healthy"]),
			TotalBytes: integer(m["size"]),
			UsedBytes:  integer(m["allocated"]),
		}
		if m["healthy"] == nil {
			p.Healthy = p.Status == "ONLINE"
		}
		if m["allocated"] == nil {
			p.UsedBytes = integer(m["used"])
		}
		p.UsedPct = pct(p.UsedBytes, p.TotalBytes)
		t.Pools = append(t.Pools, p)
	}
	for _, v := range arr(data[2]) {
		m := obj(v)
		t.Disks = append(t.Disks, model.Disk{
			Name:        str(m["name"]),
			Model:       str(m["model"]),
			Serial:      str(m["serial"]),
			SizeBytes:   integer(m["size"]),
			TempC:       num(m["temperature"]),
			SmartStatus: str(m["smart_status"]),
		})
	}
	for _, v := range arr(data[3]) {
		m := obj(v)
		dt := str(m["datetime"])
		if ms := obj(m["datetime"])["$date"]; ms != nil {
			dt = time.UnixMilli(integer(ms)).UTC().Format(time.RFC3339)
		}
		t.Alerts = append(t.Alerts, model.NASAlert{
			UUID:      str(m["uuid"]),
			Level:     str(m["level"]),
			Formatted: str(m["formatted"]),
			Datetime:  dt,
			Dismissed: yes(m["dismissed"]),
		})
	}
	return t, nil
}

func (r *rpc) realtime(t *model.NAS) {
	r.conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	if _, e := r.call("core.subscribe", "reporting.realtime"); e != nil {
		return
	}
	for {
		var m M
		if r.conn.ReadJSON(&m) != nil {
			return
		}
		f := obj(obj(m["params"])["fields"])
		if f == nil {
			continue
		}
		cpu := obj(f["cpu"])
		if all := obj(cpu["cpu"]); all != nil {
			cpu = all
		}
		if cpu["usage"] != nil {
			t.CPUPct = num(cpu["usage"])
		}
		mem := obj(f["memory"])
		if mem["physical_memory_total"] != nil {
			t.MemTotal = integer(mem["physical_memory_total"])
		}
		if mem["physical_memory_available"] != nil {
			t.MemUsed = t.MemTotal - integer(mem["physical_memory_available"])
		}
		return
	}
}
