package alert

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

func TestTransition(t *testing.T) {
	db, e := storage.Open(":memory:")
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	a := New(config.Alerting{CPU: 80, Memory: 85, Disk: 90, Cooldown: time.Minute}, db)
	now := time.Now()
	for i := 0; i < 2; i++ {
		a.Evaluate("d", true, map[string]float64{"cpu_pct": 81, "mem_pct": 86, "disk_pct": 90}, &model.NAS{Pools: []model.Pool{{Name: "tank", Status: "DEGRADED"}}, Alerts: []model.NASAlert{{UUID: "1"}, {UUID: "2", Dismissed: true}}}, now)
	}
	if a.Count() != 5 {
		t.Fatal(a.Count())
	}
	for _, delta := range []time.Duration{0, time.Second, time.Minute} {
		a.Evaluate("d", false, nil, nil, now.Add(delta))
	}
	a.Evaluate("d", true, nil, nil, now.Add(2*time.Minute))
	v, e := db.Alerts(50)
	if e != nil || len(v) != 13 || a.Count() != 0 || v[0].Level != "recovery" {
		t.Fatal(v, e)
	}
}

func TestSendTest(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer abc" || r.Method != "POST" {
			t.Error("invalid notification")
		}
	}))
	defer srv.Close()
	a := New(config.Alerting{Channels: []config.Channel{{Type: "webhook", URL: srv.URL, Token: "abc"}}}, nil)
	if e := a.SendTest(context.Background()); e != nil {
		t.Fatal(e)
	}
}
