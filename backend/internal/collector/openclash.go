package collector

import (
	"context"
	"errors"
	"strings"
	"sync"
	"time"

	"pom/internal/model"
)

type clash struct {
	*remote
	mu       sync.Mutex
	up, down float64
	last     time.Time
}

func (c *clash) Poll(ctx context.Context) (any, error) {
	version, e := c.get(ctx, "/version")
	if e != nil {
		return nil, e
	}
	config, e := c.get(ctx, "/configs")
	if e != nil {
		return nil, e
	}
	connections, e := c.get(ctx, "/connections")
	if e != nil {
		return nil, e
	}
	x, y := obj(config), obj(connections)
	if x == nil || y == nil || obj(version) == nil {
		return nil, errors.New("invalid Mihomo response")
	}
	up, down := c.rates()
	return model.Clash{
		Version:          str(obj(version)["version"]),
		Mode:             str(x["mode"]),
		AllowLan:         yes(x["allow-lan"]),
		LogLevel:         str(x["log-level"]),
		Ipv6:             yes(x["ipv6"]),
		TunEnabled:       yes(obj(x["tun"])["enable"]),
		MemoryBytes:      integer(y["memory"]),
		UpBps:            up,
		DownBps:          down,
		ConnectionsCount: len(arr(y["connections"])),
		UploadTotal:      integer(y["uploadTotal"]),
		DownloadTotal:    integer(y["downloadTotal"]),
	}, nil
}

func (c *clash) rates() (float64, float64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if time.Since(c.last) > 5*time.Second {
		return 0, 0
	}
	return c.up, c.down
}

func (c *clash) stream(ctx context.Context, channel string, send func(M)) {
	for ctx.Err() == nil {
		conn, e := c.ws(ctx, "/"+channel)
		if e == nil {
			stop := context.AfterFunc(ctx, func() { conn.Close() })
			for {
				var v M
				if channel == "traffic" {
					conn.SetReadDeadline(time.Now().Add(10 * time.Second))
				}
				if conn.ReadJSON(&v) != nil {
					break
				}
				if channel == "traffic" {
					c.mu.Lock()
					c.up = num(v["up"])
					c.down = num(v["down"])
					c.last = time.Now()
					c.mu.Unlock()
				} else {
					send(v)
				}
			}
			stop()
			conn.Close()
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(3 * time.Second):
		}
	}
}

func (c *clash) Do(ctx context.Context, q Command) (any, error) {
	name := esc(q.Name)
	switch q.Op {
	case "proxies", "connections", "rules", "providers/proxies", "providers/rules":
		return c.get(ctx, "/"+q.Op)
	case "select":
		return c.request(ctx, "PUT", "/proxies/"+name, q.Body)
	case "delay", "group-delay":
		path := "/proxies/"
		if q.Op == "group-delay" {
			path = "/group/"
		}
		v, e := c.get(ctx, path+name+"/delay?"+q.Query.Encode())
		if e != nil {
			return nil, e
		}
		if q.Op == "delay" {
			return M{"delay_ms": obj(v)["delay"]}, nil
		}
		return M{"delays": v}, nil
	case "close":
		p := "/connections"
		if name != "" {
			p += "/" + name
		}
		return c.request(ctx, "DELETE", p, nil)
	case "update/proxies", "update/rules":
		return c.request(ctx, "PUT", "/providers/"+strings.TrimPrefix(q.Op, "update/")+"/"+name, nil)
	case "config":
		return c.request(ctx, "PATCH", "/configs", q.Body)
	case "reload":
		return c.request(ctx, "PUT", "/configs?force=true", M{"path": ""})
	case "flush-fakeip", "flush-dns":
		return c.request(ctx, "POST", "/cache/"+strings.TrimPrefix(q.Op, "flush-")+"/flush", nil)
	}
	return nil, ErrInvalid
}
