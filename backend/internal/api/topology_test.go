package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"pom/internal/alert"
	"pom/internal/collector"
	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

func callAPI(t *testing.T, h http.Handler, method, path, body string, status int) string {
	t.Helper()
	r := httptest.NewRequest(method, "/api/v1/"+path, strings.NewReader(body))
	if status != 401 {
		r.Header.Set("Authorization", "Bearer secret")
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	raw := w.Body.String()
	var env model.Envelope
	if w.Code != status || json.Unmarshal(w.Body.Bytes(), &env) != nil || env.OK != (status == 200) || env.Timestamp.IsZero() || strings.Contains(raw, "private-") {
		t.Fatalf("%s %s: %d %s", method, path, w.Code, raw)
	}
	return raw
}

func TestDemoTopology(t *testing.T) {
	h, _ := setup(t)
	for _, path := range []string{"topology", "switch/huawei-sw/status", "devices/mikrotik/interface-prefs"} {
		callAPI(t, h, "GET", path, "", 401)
	}
	var status struct{ Data model.Switch }
	if json.Unmarshal([]byte(callAPI(t, h, "GET", "switch/huawei-sw/status", "", 200)), &status) != nil || len(status.Data.Interfaces) != 28 || status.Data.PoeTotalW <= 0 || status.Data.Interfaces[24].SpeedMbps != 10000 || status.Data.Interfaces[0].SpeedMbps != 1000 {
		t.Fatal(status)
	}
	raw := callAPI(t, h, "GET", "topology", "", 200)
	for _, key := range []string{"三楼机房", "二楼弱电柜", "客厅", "上联主路由", "WAN1 中国电信", "WAN2 中国联通", `"from_id":"huawei-sw"`, `"to_id":"pve"`, `"uptime_sec":285970`} {
		if !strings.Contains(raw, key) {
			t.Errorf("missing %s", key)
		}
	}
	callAPI(t, h, "PUT", "devices/mikrotik/interface-prefs", `{"prefs":[{"name":"ether1","alias":"hidden-test","pinned":true,"hidden":true}]}`, 200)
	if strings.Contains(callAPI(t, h, "GET", "topology", "", 200), "hidden-test") {
		t.Fatal("hidden port pinned")
	}
	callAPI(t, h, "GET", "switch/pve/status", "", 404)
}

func TestSNMPAndLayout(t *testing.T) {
	db, e := storage.Open(":memory:")
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	c := config.Config{}
	a := alert.New(c.Alerting, db)
	hub := NewHub()
	defer hub.Close()
	start := func() http.Handler {
		m, e := collector.New(c, db, a, nil)
		if e != nil {
			t.Fatal(e)
		}
		return New("secret", m, db, a, hub)
	}
	h := start()
	call := func(method, path, body string, status int) string { return callAPI(t, h, method, path, body, status) }
	const v2 = `{"type":"snmp","url":"snmp://localhost","snmp":{"version":"v2c"`
	const v3 = `{"type":"snmp","url":"udp://localhost:1161","snmp":{"version":"v3","username":"pom","auth_proto":"SHA256","priv_proto":"AES"`
	badRequest := func(method, path, body, message string) {
		t.Helper()
		raw := call(method, path, body, 400)
		var env model.Envelope
		if json.Unmarshal([]byte(raw), &env) != nil || env.Error == nil || env.Error.Code != "BAD_REQUEST" || env.Error.Message != message {
			t.Fatalf("want BAD_REQUEST %q, got %s", message, raw)
		}
	}
	badRequest("POST", "devices", v2+`},"id":"bad"}`, "SNMP community is required")
	badRequest("POST", "devices", v3+`,"priv_pass":"private-priv"},"id":"bad"}`, "invalid SNMP authentication settings")
	badRequest("POST", "devices", v3+`,"auth_pass":"private-auth"},"id":"bad"}`, "invalid SNMP privacy settings")
	badRequest("POST", "devices", `{"id":"a","type":"private-type","url":"https://lab","token":"private-token","password":"private-pass"}`, "unknown device type")
	badRequest("POST", "devices", `{"private-key":"private-value"}`, "unknown JSON field")
	badRequest("POST", "devices", `{"token":"private-token"`, "invalid JSON body")
	badRequest("POST", "devices", `{"token":"`+strings.Repeat("X", 65536)+`"}`, "request body exceeds 65536 bytes")
	badRequest("PUT", "topology", `{} {}`, "expected a single JSON object")
	badRequest("PUT", "topology", `{"zones":"private-value"}`, "invalid JSON value type")
	call("POST", "devices", v2+`,"community":"private-ro"},"id":"a"}`, 200)
	call("POST", "devices", v3+`,"auth_pass":"private-auth","priv_pass":"private-priv"},"id":"b"}`, 200)
	badRequest("PUT", "devices/a", `{"id":"b"}`, "device id does not match path")
	badRequest("PUT", "devices/b", v3+`,"auth_pass":"short"}}`, "invalid SNMP authentication settings")
	badRequest("PUT", "devices/a", `{"type":"snmp","url":"snmp://user:private-pass@sw"}`, "invalid device URL")
	call("PUT", "devices/a", v2+`,"community":""}}`, 200)
	call("PUT", "devices/b", v3+`,"auth_pass":""}}`, 200)
	raw := call("GET", "devices/config", "", 200)
	for _, key := range []string{"has_community", "has_auth_pass", "has_priv_pass"} {
		if !strings.Contains(raw, `"`+key+`":true`) {
			t.Fatal(raw)
		}
	}
	ds, e := db.LoadDevices(nil)
	if e != nil || len(ds) != 2 || ds[0].SNMP.Community != "private-ro" || ds[1].SNMP.AuthPass != "private-auth" || ds[1].SNMP.PrivPass != "private-priv" {
		t.Fatal("credential persistence", e)
	}
	call("PUT", "topology", `{"zones":[{"id":"z","name":"机柜"}],"placements":[{"device_id":"a","zone_id":"z"},{"device_id":"b","parent_id":"a","uplink_port":"ge1"}]}`, 200)
	for ps, message := range map[string]string{
		`{"device_id":"a","parent_id":"a"}`:                                   "cycle detected",
		`{"device_id":"a","parent_id":"b"},{"device_id":"b","parent_id":"a"}`: "cycle detected",
		`{"device_id":"a"},{"device_id":"a"}`:                                 "duplicate device id",
		`{"device_id":"b","zone_id":"missing"}`:                               "unknown zone id",
		`{"device_id":"a","parent_id":"unknown"}`:                             "unknown parent id",
		`{"device_id":"private-id"}`:                                          "unknown device id",
	} {
		badRequest("PUT", "topology", `{"zones":[],"placements":[`+ps+`]}`, message)
	}
	badRequest("PUT", "topology", `{"zones":[{"id":"z","name":"A"},{"id":"z","name":"B"}],"placements":[]}`, "duplicate zone id")
	const path = "devices/a/interface-prefs"
	badRequest("PUT", path, `{}`, "prefs array is required")
	badRequest("PUT", path, `{"prefs":[{"name":" "}]}`, "interface name is required")
	badRequest("PUT", path, `{"prefs":[{"name":"ge1"},{"name":"ge1"}]}`, "duplicate interface name")
	call("PUT", path, `{"prefs":[{"name":"ge1","alias":"A","pinned":true}]}`, 200)
	h = start()
	raw = call("GET", "topology", "", 200)
	if !strings.Contains(raw, "机柜") || !strings.Contains(raw, `"from_id":"a"`) {
		t.Fatal(raw)
	}
	if !strings.Contains(call("GET", path, "", 200), `"alias":"A"`) {
		t.Fatal("prefs missing")
	}
	call("PUT", path, `{"prefs":[{"name":"ge1","alias":"B","hidden":true}]}`, 200)
	if !strings.Contains(call("GET", path, "", 200), `"alias":"B"`) {
		t.Fatal("update missing")
	}
	call("PUT", path, `{"prefs":[]}`, 200)
	if !strings.Contains(call("GET", path, "", 200), `"prefs":[]`) {
		t.Fatal("clear failed")
	}
	call("PUT", path, `{"prefs":[{"name":"ge1"}]}`, 200)
	call("DELETE", "devices/a", "", 200)
	call("GET", path, "", 404)
	l, e := db.Layout()
	if e != nil || len(l.Placements) != 1 || l.Placements[0].ParentID != "" || l.Placements[0].UplinkPort != "" {
		t.Fatal(l, e)
	}
	if prefs, e := db.Preferences(""); e != nil || len(prefs) != 0 {
		t.Fatal(prefs, e)
	}
}

func TestDemoLayoutIsolation(t *testing.T) {
	t.Setenv("POM_DEMO", "true")
	c, e := config.Load("../../config.example.yaml")
	if e != nil {
		t.Fatal(e)
	}
	db, e := storage.Open(":memory:")
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	a := alert.New(c.Alerting, db)
	hub := NewHub()
	defer hub.Close()
	start := func() http.Handler {
		m, e := collector.New(c, db, a, nil)
		if e != nil {
			t.Fatal(e)
		}
		return New("secret", m, db, a, hub)
	}
	h := start()
	callAPI(t, h, "PUT", "topology", `{"zones":[{"id":"lab","name":"DemoLab"}],"placements":[{"device_id":"mikrotik","zone_id":"lab"}]}`, 200)
	callAPI(t, h, "PUT", "devices/mikrotik/interface-prefs", `{"prefs":[]}`, 200)
	raw := callAPI(t, start(), "GET", "topology", "", 200)
	if !strings.Contains(raw, "DemoLab") || strings.Contains(raw, "WAN1 中国电信") {
		t.Fatal("demo changes lost")
	}
	if l, e := db.Layout(); e != nil || len(l.Zones) != 0 || len(l.Placements) != 0 {
		t.Fatal("demo leaked into real layout")
	}
}
