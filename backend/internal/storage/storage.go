package storage

import (
	"context"
	"database/sql"
	"encoding/json"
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
	dir := filepath.Dir(path)
	if e := os.MkdirAll(dir, 0755); e != nil {
		return nil, e
	}
	if f, e := os.CreateTemp(dir, ".pom-writecheck-*"); e != nil {
		return nil, errors.New("data dir not writable " + dir + ": " + e.Error())
	} else {
		name := f.Name()
		_ = f.Close()
		_ = os.Remove(name)
	}
	db, e := sql.Open("sqlite", path)
	if e != nil {
		return nil, e
	}
	db.SetMaxOpenConns(1)
	schema := `PRAGMA busy_timeout=5000; PRAGMA journal_mode=WAL;
 CREATE TABLE IF NOT EXISTS devices(
 id TEXT PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, url TEXT NOT NULL,
 username TEXT NOT NULL, password TEXT NOT NULL, token TEXT NOT NULL, api_key TEXT NOT NULL,
 insecure_skip_verify INTEGER NOT NULL, enabled INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS demo_topology(id INTEGER PRIMARY KEY CHECK(id=1), layout TEXT NOT NULL,prefs TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS zones(id TEXT PRIMARY KEY,name TEXT NOT NULL,sort_order INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS device_placements(device_id TEXT PRIMARY KEY,zone_id TEXT NOT NULL,parent_id TEXT NOT NULL,uplink_port TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS interface_prefs(device_id TEXT,name TEXT,alias TEXT NOT NULL,pinned INTEGER NOT NULL,hidden INTEGER NOT NULL,PRIMARY KEY(device_id,name));
 CREATE TABLE IF NOT EXISTS deleted_devices(id TEXT PRIMARY KEY);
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
		return nil, errors.New("open sqlite " + path + ": " + e.Error())
	}
	var present int
	e = db.QueryRow("SELECT count(*) FROM pragma_table_info('devices') WHERE name='snmp'").Scan(&present)
	if e == nil && present == 0 {
		_, e = db.Exec("ALTER TABLE devices ADD COLUMN snmp TEXT NOT NULL DEFAULT '{}'")
	}
	if e != nil {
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

const deviceColumns = "id,name,type,url,username,password,token,api_key,insecure_skip_verify,enabled,snmp"
const insertDevice = "INSERT INTO devices(" + deviceColumns + ",created_at,updated_at) SELECT ?,?,?,?,?,?,?,?,?,?,?,?,?"

func deviceArgs(d config.Device) []any {
	now := time.Now().UnixMilli()
	raw, _ := json.Marshal(d.SNMP)
	return []any{d.ID, d.Name, d.Type, d.URL, d.Username, d.Password, d.Token, d.APIKey, d.Insecure, d.IsEnabled(), string(raw), now, now}
}

// LoadDevices seeds only new IDs. A deletion must survive a restart with the same YAML.
func (s *Store) LoadDevices(seed []config.Device) ([]config.Device, error) {
	tx, err := s.Begin()
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	for _, d := range seed {
		if _, err = tx.Exec(insertDevice+" WHERE NOT EXISTS (SELECT 1 FROM deleted_devices WHERE id=?) ON CONFLICT(id) DO NOTHING", append(deviceArgs(d), d.ID)...); err != nil {
			return nil, err
		}
	}
	rows, err := tx.Query("SELECT " + deviceColumns + " FROM devices ORDER BY rowid")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var devices []config.Device
	for rows.Next() {
		var d config.Device
		var raw string
		if err = rows.Scan(&d.ID, &d.Name, &d.Type, &d.URL, &d.Username, &d.Password, &d.Token, &d.APIKey, &d.Insecure, &d.Enabled, &raw); err != nil {
			return nil, err
		}
		if err = json.Unmarshal([]byte(raw), &d.SNMP); err != nil {
			return nil, err
		}
		if err = d.Validate(); err != nil {
			return nil, err
		}
		devices = append(devices, d)
	}
	if err = rows.Err(); err != nil {
		return nil, err
	}
	return devices, tx.Commit()
}

func (s *Store) SaveDevice(d config.Device) error {
	_, err := s.Exec(insertDevice+` ON CONFLICT(id) DO UPDATE SET
 snmp=excluded.snmp,name=excluded.name,type=excluded.type,url=excluded.url,username=excluded.username,
 password=excluded.password,token=excluded.token,api_key=excluded.api_key,
 insecure_skip_verify=excluded.insecure_skip_verify,enabled=excluded.enabled,updated_at=excluded.updated_at`, deviceArgs(d)...)
	return err
}

func (s *Store) DeleteDevice(id string) error {
	tx, err := s.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if _, err = tx.Exec("INSERT OR IGNORE INTO deleted_devices(id) VALUES(?)", id); err != nil {
		return err
	}
	for _, q := range []string{"DELETE FROM device_placements WHERE device_id=?", "DELETE FROM interface_prefs WHERE device_id=?", "UPDATE device_placements SET parent_id='',uplink_port='' WHERE parent_id=?"} {
		if _, err = tx.Exec(q, id); err != nil {
			return err
		}
	}
	if _, err = tx.Exec("DELETE FROM devices WHERE id=?", id); err != nil {
		return err
	}
	return tx.Commit()
}
