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
	m, e := collector.New(c, db, a, h.Publish)
	if e != nil {
		t.Fatal(e)
	}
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

func TestDeviceManagement(t *testing.T) {
	hits := make(chan string, 8)
	stopped := make(chan struct{})
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits <- r.Header.Get("Authorization")
		if r.URL.Path == "/block/api2/json/cluster/resources" {
			<-r.Context().Done()
			close(stopped)
			return
		}
		if r.URL.Path != "/api2/json/cluster/resources" {
			w.WriteHeader(503)
			return
		}
		w.Write([]byte(`{"data":[]}`))
	}))
	defer upstream.Close()
	c, err := config.Load(t.TempDir() + "/missing.yaml")
	if err != nil {
		t.Fatal(err)
	}
	c.Interval = time.Hour
	db, err := storage.Open(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	a := alert.New(c.Alerting, db)
	hub := NewHub()
	defer hub.Close()
	m, err := collector.New(c, db, a, hub.Publish)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { defer close(done); m.Run(ctx) }()
	defer func() { cancel(); <-done }()
	h := New("secret", m, db, a, hub)
	const base = "/api/v1/devices"
	request := func(method, path, body string, status int, fragment string) {
		t.Helper()
		r := httptest.NewRequest(method, base+path, strings.NewReader(body))
		if status != 401 {
			r.Header.Set("Authorization", "Bearer secret")
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		raw := w.Body.String()
		var v model.Envelope
		if w.Code != status || json.Unmarshal(w.Body.Bytes(), &v) != nil || v.OK != (status == 200) || !strings.Contains(raw, fragment) || strings.Contains(raw, "private") || strings.Contains(raw, `"password":`) || strings.Contains(raw, `"token":`) || strings.Contains(raw, `"api_key":`) {
			t.Fatalf("%s %s: %d %s", method, path, w.Code, raw)
		}
	}
	hit := func() {
		t.Helper()
		select {
		case auth := <-hits:
			if auth != "PVEAPIToken=private-token" {
				t.Fatal("wrong upstream token")
			}
		case <-time.After(2 * time.Second):
			t.Fatal("no immediate poll")
		}
	}
	request("GET", "/config", "", 401, "UNAUTHORIZED")
	request("GET", "/config", "", 200, `"data":[]`)
	request("POST", "", `{"id":"bad","url":"file:///etc","type":"pve"}`, 400, "BAD_REQUEST")
	body := `{"id":"lab","type":"pve","url":"` + upstream.URL + `","token":"private-token","password":"private-pw","api_key":"private-key"}`
	request("POST", "", body, 200, `"has_api_key":true`)
	hit()
	request("POST", "", body, 409, "CONFLICT")
	update := `{"type":"pve","name":"new","url":"` + upstream.URL + `","password":"","token":""`
	request("PUT", "/lab", update+"}", 200, `"has_password":true`)
	hit()
	request("GET", "/config", "", 200, `"has_token":true`)
	ds, err := db.LoadDevices(nil)
	if err != nil || len(ds) != 1 || ds[0].Password != "private-pw" || ds[0].APIKey != "private-key" || ds[0].Name != "new" {
		t.Fatal("lost credentials or update", err)
	}
	restarted, err := collector.New(c, db, a, nil)
	if err != nil || restarted.Demo() || len(restarted.Devices()) != 1 {
		t.Fatal("failed startup with saved device", err)
	}
	request("PUT", "/lab", update+`,"enabled":false}`, 200, `"enabled":false`)
	request("GET", "", "", 200, `"data":[]`)
	request("POST", "/lab/test", "", 200, `"online":true`)
	hit()
	request("PUT", "/lab", `{"type":"pve","url":"`+upstream.URL+`/fail"}`, 200, `"enabled":false`)
	request("POST", "/lab/test", "", 200, `"error":"device HTTP 503"`)
	hit()
	request("PUT", "/lab", `{"type":"pve","url":"`+upstream.URL+`/block","enabled":true}`, 200, `"enabled":true`)
	hit()
	request("DELETE", "/lab", "", 200, `"data":{}`)
	select {
	case <-stopped:
	case <-time.After(2 * time.Second):
		t.Fatal("delete did not cancel in-flight poll")
	}
	request("GET", "/config", "", 200, `"data":[]`)
	request("POST", "/lab/test", "", 404, "NOT_FOUND")
	request("DELETE", "/lab", "", 404, "NOT_FOUND")
	h = New("", m, db, a, hub)
	request("GET", "/config", "", 403, "TOKEN_REQUIRED")
}
