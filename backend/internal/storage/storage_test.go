package storage

import (
	"path/filepath"
	"testing"
	"time"

	"pom/internal/config"
)

func TestSeries(t *testing.T) {
	db, e := Open(filepath.Join(t.TempDir(), "test.db"))
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	var journal string
	if e = db.QueryRow("PRAGMA journal_mode").Scan(&journal); e != nil || journal != "wal" {
		t.Fatal(journal, e)
	}
	now := time.Now().UTC().Truncate(time.Hour).Add(time.Minute)
	r := config.Retention{Raw: 24 * time.Hour, Five: 720 * time.Hour, Hour: 8760 * time.Hour}
	for i, v := range []float64{1, 8, 3} {
		if e = db.Write("a", now.Add(-time.Duration(i)*time.Second), map[string]float64{"cpu_pct": v}); e != nil {
			t.Fatal(e)
		}
		if i != 0 {
			if e = db.Maintain(now, r); e != nil {
				t.Fatal(e)
			}
		}
	}
	if e = db.Maintain(now, r); e != nil {
		t.Fatal(e)
	}
	for k, res := range map[string]string{"1h": "raw", "24h": "raw", "7d": "5m", "30d": "5m", "1y": "1h"} {
		s, e := db.Series("a", "cpu_pct", k, now)
		if e != nil || s.Resolution != res || s.Unit != "%" {
			t.Fatal(s, e)
		}
		if res == "raw" {
			if len(s.Points) != 3 {
				t.Fatal(s)
			}
		} else if len(s.Points) != 1 || s.Points[0].Avg != 4 || s.Points[0].Max != 8 || s.Points[0].Min != 1 {
			t.Fatal(s)
		}
	}
	for _, v := range []struct {
		days  int
		table string
	}{{2, "metrics_raw"}, {31, "metrics_5m"}, {366, "metrics_1h"}} {
		if e = db.Maintain(now.AddDate(0, 0, v.days), r); e != nil {
			t.Fatal(e)
		}
		var n int
		if e = db.QueryRow("SELECT count(*) FROM " + v.table).Scan(&n); e != nil || n != 0 {
			t.Fatal(n, e)
		}
	}
}

func TestSeedDevices(t *testing.T) {
	db, err := Open(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	seed := []config.Device{{ID: "lab", Name: "lab", Type: "pve", URL: "https://lab", Token: "initial"}}
	ds, err := db.LoadDevices(seed)
	if err != nil || len(ds) != 1 || !ds[0].IsEnabled() {
		t.Fatal(err)
	}
	ds[0].Token = "changed"
	if err = db.SaveDevice(ds[0]); err != nil {
		t.Fatal(err)
	}
	ds, err = db.LoadDevices(seed)
	if err != nil || len(ds) != 1 || ds[0].Token != "changed" {
		t.Fatal("seed overwrote database", err)
	}
	if err = db.DeleteDevice("lab"); err != nil {
		t.Fatal(err)
	}
	ds, err = db.LoadDevices(seed)
	if err != nil || len(ds) != 0 {
		t.Fatal("deleted device reimported", err)
	}
}
