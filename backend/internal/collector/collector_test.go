package collector

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"pom/internal/config"
	"pom/internal/model"
)

func TestNASWebsocket(t *testing.T) {
	for _, username := range []string{"", "pom"} {
		t.Run("user-"+username, func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != "/api/current" {
					http.NotFound(w, r)
					return
				}
				u := websocket.Upgrader{}
				c, e := u.Upgrade(w, r, nil)
				if e != nil {
					return
				}
				defer c.Close()
				for {
					var req M
					if c.ReadJSON(&req) != nil {
						return
					}
					var result any = []M{}
					switch req["method"] {
					case "auth.login_ex":
						if username == "" || obj(arr(req["params"])[0])["api_key"] != "secret" {
							t.Error(req)
						}
						result = M{"response_type": "SUCCESS"}
					case "auth.login_with_api_key":
						if username != "" || arr(req["params"])[0] != "secret" {
							t.Error(req)
						}
						result = true
					case "system.info":
						result = M{"hostname": "nas"}
					case "pool.query":
						result = []M{{"name": "tank", "size": 100, "allocated": 45, "status": "ONLINE"}}
					case "disk.query", "alert.list", "alert.dismiss":
					case "core.subscribe":
						result = 1
					default:
						t.Error(req)
					}
					if c.WriteJSON(M{"jsonrpc": "2.0", "id": req["id"], "result": result}) != nil {
						return
					}
					if req["method"] == "core.subscribe" {
						c.WriteJSON(M{
							"method": "collection_update",
							"params": M{"fields": M{"cpu": M{"cpu": M{"usage": 22}}, "memory": M{"physical_memory_total": 80, "physical_memory_available": 10}}},
						})
					}
				}
			}))
			defer srv.Close()
			n := nas{newRemote(config.Device{Type: "truenas", Username: username, URL: srv.URL, APIKey: "secret"})}
			v, e := n.Poll(context.Background())
			if e != nil {
				t.Fatal(e)
			}
			x := v.(model.NAS)
			if x.CPUPct != 22 || x.MemUsed != 70 || x.Pools[0].UsedPct != 45 {
				t.Fatal(x)
			}
			if _, e = n.Do(context.Background(), Command{Name: "1"}); e != nil {
				t.Fatal(e)
			}
		})
	}
}

func TestREST(t *testing.T) {
	var count atomic.Int64
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path := r.URL.Path
		if path == "/api/current" || path == "/websocket" {
			http.NotFound(w, r)
			return
		}
		var v any = []M{}
		auth := "Bearer key"
		switch path {
		case "/api/v2.0/system/info":
			v = M{"hostname": "vault"}
		case "/api/v2.0/pool", "/api/v2.0/disk", "/api/v2.0/alert/list":
		case "/api/v2.0/alert/dismiss":
			if r.Method != "POST" {
				t.Error(r.Method)
			}
		case "/api2/json/cluster/resources":
			auth = "PVEAPIToken=u!id=k"
			v = M{"data": []M{{"type": "node", "node": "a", "status": "online"}}}
		case "/api2/json/nodes/a/status":
			auth = "PVEAPIToken=u!id=k"
			v = M{"data": M{"cpu": 0.5, "loadavg": []string{"0.4"}}}
		case "/api2/json/nodes/a/qemu/100/status/start":
			auth = "PVEAPIToken=u!id=k"
			if r.Method != "POST" {
				t.Error(r.Method)
			}
		case "/proxies/HK 01/delay":
			v = M{"delay": 19}
		case "/proxies/Proxy":
			if r.Method != "PUT" {
				t.Error(r.Method)
			}
		case "/rest/system/resource":
			auth = "Basic dTpw"
			v = []M{{"cpu-load": "13", "total-memory": "100", "free-memory": "79"}}
		case "/rest/system/identity", "/rest/system/health", "/rest/ip/dhcp-server/lease":
			auth = "Basic dTpw"
		case "/rest/interface":
			auth = "Basic dTpw"
			v = []M{{".id": "*1", "name": "wan", "rx-byte": fmt.Sprint(count.Add(100))}}
		case "/rest/interface/*1":
			auth = "Basic dTpw"
			if r.Method != "PATCH" {
				t.Error(r.Method)
			}
		default:
			t.Error(path)
			http.NotFound(w, r)
			return
		}
		if r.Header.Get("Authorization") != auth {
			t.Error(path, "bad auth")
		}
		json.NewEncoder(w).Encode(v)
	}))
	defer srv.Close()
	ctx := context.Background()
	n := nas{newRemote(config.Device{Type: "truenas", URL: srv.URL, APIKey: "key"})}
	if v, e := n.Poll(ctx); e != nil || v.(model.NAS).Hostname != "vault" {
		t.Fatal(v, e)
	}
	if _, e := n.Do(ctx, Command{Name: "alert"}); e != nil {
		t.Fatal(e)
	}
	p := pve{newRemote(config.Device{Type: "pve", URL: srv.URL, Token: "u!id=k"})}
	if v, e := p.Poll(ctx); e != nil || v.(model.Cluster).Nodes[0].CPUPct != 50 {
		t.Fatal(v, e)
	}
	if _, e := p.Do(ctx, Command{Node: "a", Kind: "qemu", VMID: "100", Body: M{"action": "start"}}); e != nil {
		t.Fatal(e)
	}
	c := clash{remote: newRemote(config.Device{Type: "openclash", URL: srv.URL, Token: "key"})}
	if v, e := c.Do(ctx, Command{Op: "delay", Name: "HK 01"}); e != nil || integer(obj(v)["delay_ms"]) != 19 {
		t.Fatal(v, e)
	}
	if _, e := c.Do(ctx, Command{Op: "select", Name: "Proxy", Body: M{"name": "HK 01"}}); e != nil {
		t.Fatal(e)
	}
	r := mikrotik{remote: newRemote(config.Device{Type: "mikrotik", URL: srv.URL, Username: "u", Password: "p"})}
	if v, e := r.Poll(ctx); e != nil || v.(model.Router).MemUsed != 21 {
		t.Fatal(v, e)
	}
	r.at = time.Now().Add(-time.Second)
	if v, e := r.Poll(ctx); e != nil || v.(model.Router).Interfaces[0].RxBps <= 0 {
		t.Fatal(v, e)
	}
	if _, e := r.Do(ctx, Command{Name: "wan", Body: M{"disabled": true}}); e != nil {
		t.Fatal(e)
	}
}

func TestUbusRenew(t *testing.T) {
	var sessions atomic.Int64
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var q M
		if json.NewDecoder(r.Body).Decode(&q) != nil || r.URL.Path != "/ubus" {
			t.Error("ubus")
			return
		}
		a := arr(q["params"])
		data := M{}
		switch a[2] {
		case "login":
			data["ubus_rpc_session"] = fmt.Sprint(sessions.Add(1))
		case "board":
			if a[0] == "1" {
				fmt.Fprint(w, `{"result":[6]}`)
				return
			}
			data["hostname"] = "router"
		case "info":
			data["load"] = []int{65536, 0, 0}
		case "status":
			data["wan"] = M{"statistics": M{"rx_bytes": 12}}
		}
		json.NewEncoder(w).Encode(M{"result": []any{0, data}})
	}))
	defer s.Close()
	w := wrt{remote: newRemote(config.Device{Type: "openwrt", URL: s.URL})}
	v, e := w.Poll(context.Background())
	if e != nil || sessions.Load() != 2 || v.(model.Wrt).Load[0] != 1 {
		t.Fatal(v, e)
	}
}

func TestUbusLuciFallback(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var q M
		if json.NewDecoder(r.Body).Decode(&q) != nil || r.URL.Path != "/ubus" {
			t.Error("ubus")
			return
		}
		a := arr(q["params"])
		data := M{}
		switch str(a[1]) + "." + str(a[2]) {
		case "session.login":
			data["ubus_rpc_session"] = "s1"
		case "system.board":
			data["hostname"] = "istore"
		case "system.info":
			data["load"] = []int{65536, 0, 0}
		case "network.device.status":
			fmt.Fprint(w, `{"result":[6]}`)
			return
		case "luci-rpc.getNetworkDevices":
			data["eth0"] = M{"type": "ethernet", "up": true, "stats": M{"rx_bytes": 1024, "tx_bytes": 2048}}
		}
		json.NewEncoder(w).Encode(M{"result": []any{0, data}})
	}))
	defer s.Close()
	w := wrt{remote: newRemote(config.Device{Type: "openwrt", URL: s.URL})}
	v, e := w.Poll(context.Background())
	if e != nil {
		t.Fatal(e)
	}
	got := v.(model.Wrt)
	if len(got.Interfaces) != 1 || got.Interfaces[0].Name != "eth0" || got.Interfaces[0].RxBytes != 1024 {
		t.Fatal(got)
	}
}

func TestMihomoStreams(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer key" {
			t.Error("missing stream token")
		}
		u := websocket.Upgrader{}
		c, e := u.Upgrade(w, r, nil)
		if e != nil {
			return
		}
		defer c.Close()
		switch r.URL.Path {
		case "/traffic":
			c.WriteJSON(M{"up": 11, "down": 23})
		case "/logs":
			c.WriteJSON(M{"type": "info", "payload": "hello"})
		default:
			t.Error(r.URL.Path)
		}
	}))
	defer s.Close()
	c := clash{remote: newRemote(config.Device{Type: "openclash", URL: s.URL, Token: "key"})}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	done := make(chan struct{}, 2)
	defer func() { cancel(); <-done; <-done }()
	logs := make(chan M, 2)
	for _, k := range []string{"traffic", "logs"} {
		go func() { c.stream(ctx, k, func(v M) { logs <- v }); done <- struct{}{} }()
	}
	select {
	case v := <-logs:
		if v["payload"] != "hello" {
			t.Fatal(v)
		}
	case <-ctx.Done():
		t.Fatal("missing log")
	}
	for {
		if up, down := c.rates(); up == 11 && down == 23 {
			return
		}
		select {
		case <-ctx.Done():
			t.Fatal("missing traffic")
		case <-time.After(time.Millisecond):
		}
	}
}
