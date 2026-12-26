package storage

import (
	"database/sql"
	"encoding/json"

	"pom/internal/model"
)

func (s *Store) SaveLayout(l model.Layout) error {
	tx, e := s.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	if _, e = tx.Exec("DELETE FROM device_placements; DELETE FROM zones"); e != nil {
		return e
	}
	for _, z := range l.Zones {
		if _, e = tx.Exec("INSERT INTO zones VALUES(?,?,?)", z.ID, z.Name, z.SortOrder); e != nil {
			return e
		}
	}
	for _, p := range l.Placements {
		if _, e = tx.Exec("INSERT INTO device_placements VALUES(?,?,?,?)", p.DeviceID, p.ZoneID, p.ParentID, p.UplinkPort); e != nil {
			return e
		}
	}
	return tx.Commit()
}

func (s *Store) SavePreferences(id string, prefs []model.Preference) error {
	tx, e := s.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	if _, e = tx.Exec("DELETE FROM interface_prefs WHERE device_id=?", id); e != nil {
		return e
	}
	for _, p := range prefs {
		if _, e = tx.Exec("INSERT INTO interface_prefs VALUES(?,?,?,?,?)", id, p.Name, p.Alias, p.Pinned, p.Hidden); e != nil {
			return e
		}
	}
	return tx.Commit()
}

func (s *Store) readRows(q string, scan func(*sql.Rows) error, args ...any) error {
	rows, e := s.Query(q, args...)
	if e != nil {
		return e
	}
	defer rows.Close()
	for rows.Next() {
		if e = scan(rows); e != nil {
			return e
		}
	}
	return rows.Err()
}

func (s *Store) Layout() (model.Layout, error) {
	l := model.Layout{Zones: []model.Zone{}}
	e := s.readRows("SELECT id,name,sort_order FROM zones ORDER BY sort_order,rowid", func(r *sql.Rows) error {
		var z model.Zone
		if err := r.Scan(&z.ID, &z.Name, &z.SortOrder); err != nil {
			return err
		}
		l.Zones = append(l.Zones, z)
		return nil
	})
	if e != nil {
		return l, e
	}
	e = s.readRows("SELECT device_id,zone_id,parent_id,uplink_port FROM device_placements", func(r *sql.Rows) error {
		var p model.Placement
		if err := r.Scan(&p.DeviceID, &p.ZoneID, &p.ParentID, &p.UplinkPort); err != nil {
			return err
		}
		l.Placements = append(l.Placements, p)
		return nil
	})
	return l, e
}

func (s *Store) Preferences(id string) (map[string][]model.Preference, error) {
	out := map[string][]model.Preference{}
	err := s.readRows("SELECT device_id,name,alias,pinned,hidden FROM interface_prefs WHERE ?='' OR device_id=? ORDER BY rowid", func(r *sql.Rows) error {
		var key string
		var p model.Preference
		if e := r.Scan(&key, &p.Name, &p.Alias, &p.Pinned, &p.Hidden); e != nil {
			return e
		}
		out[key] = append(out[key], p)
		return nil
	}, id, id)
	return out, err
}

// Demo 和真实设备可能共用 ID，单独保存演示编排。
func (s *Store) SaveDemoTopology(l *model.Layout, prefs map[string][]model.Preference) error {
	layout, err := json.Marshal(l)
	if err != nil {
		return err
	}
	data, err := json.Marshal(prefs)
	if err != nil {
		return err
	}
	_, err = s.Exec("INSERT OR REPLACE INTO demo_topology(id,layout,prefs) VALUES(1,?,?)", string(layout), string(data))
	return err
}

func (s *Store) LoadDemoTopology(l *model.Layout, prefs *map[string][]model.Preference) error {
	var layout, data string
	err := s.QueryRow("SELECT layout,prefs FROM demo_topology WHERE id=1").Scan(&layout, &data)
	if err == sql.ErrNoRows {
		return nil
	}
	if err != nil {
		return err
	}
	if err = json.Unmarshal([]byte(layout), l); err != nil {
		return err
	}
	return json.Unmarshal([]byte(data), prefs)
}
