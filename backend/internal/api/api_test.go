package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"pom/internal/alert"
	"pom/internal/collector"
	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

func setup(t *testing.T) (http.Handler, *collector.Manager) {
	t.Helper()
	t.Setenv("POM_DEMO", "true")
	c, e := config.Load("../../config.example.yaml")
	if e != nil {
		t.Fatal(e)
	}
	db, e := storage.Open(":memory:")
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { db.Close() })
	c.Alerting.Channels = nil
	a := alert.New(c.Alerting, db)
	h := NewHub()
	t.Cleanup(h.Close)
	m := collector.New(c, db, a, h.Publish)
	return New("secret", m, db, a, h), m
}

func TestRoutes(t *testing.T) {
	h, _ := setup(t)
	check := func(method, path, body string, status int, fragment string) {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		if status != 401 && path != "/healthz" {
			r.Header.Set("Authorization", "Bearer secret")
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var v model.Envelope
		if w.Code != status || json.Unmarshal(w.Body.Bytes(), &v) != nil || v.OK != (status == 200) || v.Timestamp.IsZero() || !strings.Contains(w.Body.String(), fragment) {
			t.Fatalf("%s %s %d %s", method, path, w.Code, w.Body.String())
		}
	}
	check("GET", "/healthz", "", 200, "ok")
	const p = "/api/v1/"
	check("GET", p+"devices?token=secret", "", 401, "UNAUTHORIZED")
	check("GET", "/ws/stream", "", 401, "UNAUTHORIZED")
	for _, path := range []string{
		"overview",
		"devices",
		"alerts?limit=5",
		"pve/pve/cluster",
		"truenas/truenas/status",
		"mikrotik/mikrotik/status",
		"openwrt/openwrt/status",
		"metrics/series?device_id=pve&metric=cpu_pct&range=1h",
	} {
		check("GET", p+path, "", 200, "data")
	}
	check("POST", p+"pve/pve/nodes/pve-a/qemu/100/action", `{"action":"stop"}`, 200, "ok")
	check("GET", p+"pve/pve/cluster", "", 200, "stopped")
	check("POST", p+"truenas/truenas/alerts/scrub-01/dismiss", "", 200, "ok")
	check("GET", p+"truenas/truenas/status", "", 200, `"dismissed":true`)
	check("POST", p+"mikrotik/mikrotik/interfaces/ether1/toggle", `{"disabled":true}`, 200, "ok")
	check("GET", p+"mikrotik/mikrotik/status", "", 200, `"disabled":true`)
	check("GET", p+"openwrt/mikrotik/status", "", 404, "NOT_FOUND")
	check("POST", p+"alerts/test", "", 502, "no notification")
	const oc = p + "openclash/openclash/"
	for _, path := range []string{"rules", "providers/proxies", "providers/rules", "connections", "status", "proxies"} {
		check("GET", oc+path, "", 200, "data")
	}
	check("PUT", oc+"proxies/Proxy", `{"name":"SG 03"}`, 200, "ok")
	check("GET", oc+"proxies", "", 200, `"now":"SG 03"`)
	check("POST", oc+"proxies/SG%2003/delay", "", 200, "delay_ms")
	check("POST", oc+"groups/Proxy/delay", "", 200, "delays")
	check("PATCH", oc+"config", `{"mode":"global","tun":{"enable":false}}`, 200, "ok")
	check("GET", oc+"status", "", 200, `"mode":"global"`)
	check("PATCH", oc+"config", `{"secret":"bad"}`, 400, "BAD_REQUEST")
	check("DELETE", oc+"connections/conn-1", "", 200, "ok")
	check("DELETE", oc+"connections", "", 200, "ok")
	check("GET", oc+"connections", "", 200, `"connections":[]`)
	for _, path := range []string{"reload", "flush-dns", "flush-fakeip"} {
		check("POST", oc+path, "", 200, "ok")
	}
	for _, path := range []string{"providers/proxies/lab", "providers/rules/lab"} {
		check("PUT", oc+path, "", 200, "ok")
	}
}

func TestStream(t *testing.T) {
	h, m := setup(t)
	s := httptest.NewServer(h)
	defer s.Close()
	c, _, e := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(s.URL, "http")+"/ws/stream?token=secret&channels=traffic,logs,overview&device_id=openclash", nil)
	if e != nil {
		t.Fatal(e)
	}
	defer c.Close()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { m.Run(ctx); close(done) }()
	defer func() { cancel(); <-done }()
	c.SetReadDeadline(time.Now().Add(6 * time.Second))
	got := map[string]bool{}
	for len(got) < 3 {
		var v model.Event
		if e = c.ReadJSON(&v); e != nil {
			t.Fatal(e)
		}
		if v.Channel != "overview" && v.DeviceID != "openclash" {
			t.Fatal(v)
		}
		got[v.Channel] = true
	}
}
