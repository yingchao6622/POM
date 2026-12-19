package storage

import (
	"context"
	"database/sql"
	"errors"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"

	_ "modernc.org/sqlite"

	"pom/internal/config"
	"pom/internal/model"
)

type Store struct{ *sql.DB }

func Open(path string) (*Store, error) {
	if e := os.MkdirAll(filepath.Dir(path), 0750); e != nil {
		return nil, e
	}
	db, e := sql.Open("sqlite", path)
	if e != nil {
		return nil, e
	}
	db.SetMaxOpenConns(1)
	schema := `PRAGMA busy_timeout=5000; PRAGMA journal_mode=WAL;
 CREATE TABLE IF NOT EXISTS metrics_raw(device_id TEXT, metric TEXT, ts INTEGER,value REAL,done INTEGER DEFAULT 0);
 CREATE INDEX IF NOT EXISTS raw_lookup ON metrics_raw(device_id,metric,ts);
 CREATE INDEX IF NOT EXISTS pending ON metrics_raw(ts) WHERE done=0;
 CREATE INDEX IF NOT EXISTS raw_time ON metrics_raw(ts);
 CREATE TABLE IF NOT EXISTS alerts(id INTEGER PRIMARY KEY,device_id TEXT,rule TEXT,level TEXT,message TEXT,ts INTEGER);`
	for _, t := range []string{"metrics_5m", "metrics_1h"} {
		schema += "CREATE TABLE IF NOT EXISTS " + t + "(device_id TEXT,metric TEXT,ts INTEGER,avg REAL,min REAL,max REAL,n INTEGER,PRIMARY KEY(device_id,metric,ts));"
		schema += "CREATE INDEX IF NOT EXISTS " + t + "_time ON " + t + "(ts);"
	}
	if _, e = db.Exec(schema); e != nil {
		db.Close()
		return nil, e
	}
	return &Store{db}, nil
}

func (s *Store) Write(id string, at time.Time, m map[string]float64) error {
	tx, e := s.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	stmt, e := tx.Prepare("INSERT INTO metrics_raw(device_id,metric,ts,value) VALUES(?,?,?,?)")
	if e != nil {
		return e
	}
	defer stmt.Close()
	for k, v := range m {
		if _, e = stmt.Exec(id, k, at.UnixMilli(), v); e != nil {
			return e
		}
	}
	return tx.Commit()
}

// Fold each sample into both resolutions exactly once, including late samples.
func (s *Store) Maintain(now time.Time, r config.Retention) error {
	tx, e := s.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	for table, width := range map[string]string{"metrics_5m": "300000", "metrics_1h": "3600000"} {
		_, e = tx.Exec("INSERT INTO " + table + " SELECT device_id,metric,ts-ts%" + width + `,avg(value),min(value),max(value),count(*) FROM metrics_raw WHERE done=0 GROUP BY 1,2,3
 ON CONFLICT(device_id,metric,ts) DO UPDATE SET avg=(avg*n+excluded.avg*excluded.n)/(n+excluded.n), min=min(min,excluded.min), max=max(max,excluded.max), n=n+excluded.n`)
		if e != nil {
			return e
		}
	}
	if _, e = tx.Exec("UPDATE metrics_raw SET done=1 WHERE done=0"); e != nil {
		return e
	}
	for table, d := range map[string]time.Duration{"metrics_raw": r.Raw, "metrics_5m": r.Five, "metrics_1h": r.Hour} {
		if _, e = tx.Exec("DELETE FROM "+table+" WHERE ts<?", now.Add(-d).UnixMilli()); e != nil {
			return e
		}
	}
	return tx.Commit()
}

func (s *Store) Run(ctx context.Context, r config.Retention) {
	tick := time.NewTicker(time.Minute)
	defer tick.Stop()
	for {
		if e := s.Maintain(time.Now(), r); e != nil {
			log.Print(e)
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}

var ErrRange = errors.New("invalid range")

func (s *Store) Series(id, key, span string, now time.Time) (model.Series, error) {
	out := model.Series{DeviceID: id, Metric: key, Range: span, Points: []model.Point{}, Unit: "count"}
	h := map[string]int{"1h": 1, "24h": 24, "7d": 168, "30d": 720, "1y": 8760}[span]
	if h == 0 {
		return out, ErrRange
	}
	for suffix, u := range map[string]string{"_pct": "%", "_bytes": "bytes", "_bps": "B/s", "_sec": "s", "_c": "°C"} {
		if strings.HasSuffix(key, suffix) {
			out.Unit = u
		}
	}
	out.Resolution = "raw"
	cols := "value,value,value"
	if h > 24 {
		cols = "avg,min,max"
		out.Resolution = "5m"
		if h > 720 {
			out.Resolution = "1h"
		}
	}
	rows, e := s.Query("SELECT ts,"+cols+" FROM metrics_"+out.Resolution+" WHERE device_id=? AND metric=? AND ts BETWEEN ? AND ? ORDER BY ts", id, key, now.Add(-time.Duration(h)*time.Hour).UnixMilli(), now.UnixMilli())
	if e != nil {
		return out, e
	}
	defer rows.Close()
	for rows.Next() {
		var p model.Point
		var ms int64
		if e = rows.Scan(&ms, &p.Avg, &p.Min, &p.Max); e != nil {
			return out, e
		}
		p.TS = time.UnixMilli(ms).UTC()
		out.Points = append(out.Points, p)
	}
	return out, rows.Err()
}

func (s *Store) Save(a model.Alert) error {
	_, e := s.Exec("INSERT INTO alerts(device_id,rule,level,message,ts) VALUES(?,?,?,?,?)", a.DeviceID, a.Rule, a.Level, a.Message, a.Timestamp.UnixMilli())
	return e
}

func (s *Store) Alerts(limit int) ([]model.Alert, error) {
	out := []model.Alert{}
	rows, e := s.Query("SELECT id,device_id,rule,level,message,ts FROM alerts ORDER BY id DESC LIMIT ?", limit)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	for rows.Next() {
		var a model.Alert
		var ms int64
		if e = rows.Scan(&a.ID, &a.DeviceID, &a.Rule, &a.Level, &a.Message, &ms); e != nil {
			return nil, e
		}
		a.Timestamp = time.UnixMilli(ms).UTC()
		out = append(out, a)
	}
	return out, rows.Err()
}
