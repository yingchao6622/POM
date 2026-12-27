package api

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	"pom/internal/alert"
	"pom/internal/collector"
	"pom/internal/config"
	"pom/internal/model"
	"pom/internal/storage"
)

func respond(w http.ResponseWriter, status int, v any, err *model.Error) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	b, e := json.Marshal(model.Envelope{OK: err == nil, Data: v, Error: err, Timestamp: time.Now().UTC()})
	if e != nil {
		fail(w, 500, "INTERNAL", "encoding failed")
		return
	}
	w.WriteHeader(status)
	w.Write(b)
}

func fail(w http.ResponseWriter, status int, code, msg string) {
	respond(w, status, nil, &model.Error{Code: code, Message: msg})
}

func bad(w http.ResponseWriter) { fail(w, 400, "BAD_REQUEST", "invalid parameters") }

func result(w http.ResponseWriter, v any, e error) {
	switch {
	case errors.Is(e, collector.ErrMissing):
		fail(w, 404, "NOT_FOUND", "resource not found")
	case errors.Is(e, collector.ErrInvalid), errors.Is(e, storage.ErrRange):
		bad(w)
	case e != nil:
		fail(w, 502, "UPSTREAM_ERROR", e.Error())
	default:
		if v == nil {
			v = model.Map{}
		}
		respond(w, 200, v, nil)
	}
}

func New(token string, m *collector.Manager, s *storage.Store, a *alert.Engine, h *Hub) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) { result(w, model.Map{"status": "ok"}, nil) })
	mux.Handle("GET /ws/stream", h)
	mux.HandleFunc("GET /api/v1/overview", func(w http.ResponseWriter, r *http.Request) { result(w, m.Overview(), nil) })
	mux.HandleFunc("GET /api/v1/devices", func(w http.ResponseWriter, r *http.Request) { result(w, m.Devices(), nil) })
	manage := func(pattern string, fn func(*http.Request) (any, error)) {
		mux.HandleFunc(pattern, func(w http.ResponseWriter, r *http.Request) {
			if token == "" {
				fail(w, 403, "TOKEN_REQUIRED", "configure api_token first")
				return
			}
			data, err := fn(r)
			var validation collector.ValidationError
			switch {
			case errors.As(err, &validation):
				fail(w, 400, "BAD_REQUEST", validation.Error())
			case errors.Is(err, collector.ErrDuplicate):
				fail(w, 409, "CONFLICT", err.Error())
			case errors.Is(err, collector.ErrDemo):
				fail(w, 409, "DEMO_MODE", err.Error())
			case err != nil && !errors.Is(err, collector.ErrInvalid) && !errors.Is(err, collector.ErrMissing):
				fail(w, 500, "STORAGE", "device operation failed")
			default:
				result(w, data, err)
			}
		})
	}
	manage("GET /api/v1/devices/config", func(*http.Request) (any, error) { return m.ListDevicesConfig(), nil })
	decode := func(r *http.Request, d any) error {
		dec := json.NewDecoder(http.MaxBytesReader(nil, r.Body, 65536))
		dec.DisallowUnknownFields()
		err := dec.Decode(d)
		if err == nil {
			err = dec.Decode(new(any))
			if err == io.EOF {
				return nil
			}
			if err == nil {
				return collector.ValidationError("expected a single JSON object")
			}
		}
		// 解码错误可能含输入值或未知字段名，只返回固定提示。
		var tooLarge *http.MaxBytesError
		var wrongType *json.UnmarshalTypeError
		switch {
		case errors.As(err, &tooLarge):
			return collector.ValidationError("request body exceeds 65536 bytes")
		case errors.As(err, &wrongType):
			return collector.ValidationError("invalid JSON value type")
		case strings.HasPrefix(err.Error(), "json: unknown field "):
			return collector.ValidationError("unknown JSON field")
		default:
			return collector.ValidationError("invalid JSON body")
		}
	}
	manage("GET /api/v1/topology", func(*http.Request) (any, error) { return m.Topology() })
	manage("PUT /api/v1/topology", func(r *http.Request) (any, error) {
		var l model.Layout
		if err := decode(r, &l); err != nil {
			return nil, err
		}
		return nil, m.SaveLayout(l)
	})
	manage("GET /api/v1/devices/{id}/interface-prefs", func(r *http.Request) (any, error) { return m.Preferences(r.PathValue("id"), nil) })
	manage("PUT /api/v1/devices/{id}/interface-prefs", func(r *http.Request) (any, error) {
		var body struct {
			Prefs []model.Preference `json:"prefs"`
		}
		if err := decode(r, &body); err != nil {
			return nil, err
		}
		if body.Prefs == nil {
			return nil, collector.ValidationError("prefs array is required")
		}
		return m.Preferences(r.PathValue("id"), body.Prefs)
	})
	mux.HandleFunc("GET /api/v1/switch/{id}/status", func(w http.ResponseWriter, r *http.Request) {
		if token == "" {
			fail(w, 403, "TOKEN_REQUIRED", "configure api_token first")
			return
		}
		data, err := m.Execute(r.Context(), r.PathValue("id"), "snmp", collector.Command{Op: "status"})
		result(w, data, err)
	})
	save := func(r *http.Request) (any, error) {
		var d config.Device
		if err := decode(r, &d); err != nil {
			return nil, err
		}
		return m.UpsertDevice(r.PathValue("id"), d)
	}
	manage("POST /api/v1/devices", save)
	manage("PUT /api/v1/devices/{id}", save)
	manage("DELETE /api/v1/devices/{id}", func(r *http.Request) (any, error) { return nil, m.DeleteDevice(r.PathValue("id")) })
	manage("POST /api/v1/devices/{id}/test", func(r *http.Request) (any, error) { return m.TestDevice(r.Context(), r.PathValue("id")) })
	mux.HandleFunc("GET /api/v1/metrics/series", func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if q.Get("device_id") == "" || q.Get("metric") == "" {
			bad(w)
			return
		}
		v, e := s.Series(q.Get("device_id"), q.Get("metric"), q.Get("range"), time.Now())
		if e != nil && e != storage.ErrRange {
			fail(w, 500, "STORAGE", "query failed")
			return
		}
		result(w, v, e)
	})
	mux.HandleFunc("GET /api/v1/alerts", func(w http.ResponseWriter, r *http.Request) {
		n := 50
		if raw := r.URL.Query().Get("limit"); raw != "" {
			var e error
			n, e = strconv.Atoi(raw)
			if e != nil || n < 1 || n > 1000 {
				bad(w)
				return
			}
		}
		v, e := s.Alerts(n)
		if e != nil {
			fail(w, 500, "STORAGE", "query failed")
			return
		}
		result(w, v, nil)
	})
	mux.HandleFunc("POST /api/v1/alerts/test", func(w http.ResponseWriter, r *http.Request) { result(w, nil, a.SendTest(r.Context())) })
	route := func(method, kind, path, op string) {
		mux.HandleFunc(method+" /api/v1/"+kind+"/{id}/"+path, func(w http.ResponseWriter, r *http.Request) {
			q, ok := parse(w, r, op)
			if !ok {
				bad(w)
				return
			}
			ctx, cancel := context.WithTimeout(r.Context(), 36*time.Second)
			defer cancel()
			v, e := m.Execute(ctx, r.PathValue("id"), kind, q)
			result(w, v, e)
		})
	}
	route("GET", "pve", "cluster", "status")
	route("POST", "pve", "nodes/{node}/{kind}/{vmid}/action", "action")
	for _, kind := range []string{"truenas", "mikrotik", "openwrt", "openclash"} {
		route("GET", kind, "status", "status")
	}
	route("POST", "truenas", "alerts/{name}/dismiss", "dismiss")
	route("POST", "mikrotik", "interfaces/{name}/toggle", "toggle")
	oc := func(method, path, op string) { route(method, "openclash", path, op) }
	for _, p := range []string{"proxies", "connections", "rules", "providers/proxies", "providers/rules"} {
		oc("GET", p, p)
	}
	oc("PUT", "proxies/{name}", "select")
	oc("POST", "proxies/{name}/delay", "delay")
	oc("POST", "groups/{name}/delay", "group-delay")
	oc("DELETE", "connections", "close")
	oc("DELETE", "connections/{name}", "close")
	for _, k := range []string{"proxies", "rules"} {
		oc("PUT", "providers/"+k+"/{name}", "update/"+k)
	}
	oc("PATCH", "config", "config")
	for _, p := range []string{"reload", "flush-fakeip", "flush-dns"} {
		oc("POST", p, p)
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
		if r.Method == "OPTIONS" {
			w.WriteHeader(204)
			return
		}
		if token != "" && r.URL.Path != "/healthz" {
			auth := r.Header.Get("Authorization")
			provided := ""
			if strings.HasPrefix(auth, "Bearer ") {
				provided = strings.TrimPrefix(auth, "Bearer ")
			} else if r.URL.Path == "/ws/stream" {
				provided = r.URL.Query().Get("token")
			}
			if subtle.ConstantTimeCompare([]byte(provided), []byte(token)) != 1 {
				fail(w, 401, "UNAUTHORIZED", "invalid token")
				return
			}
		}
		if _, pattern := mux.Handler(r); pattern == "" {
			fail(w, 404, "NOT_FOUND", "route not found")
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func parse(w http.ResponseWriter, r *http.Request, op string) (collector.Command, bool) {
	q := collector.Command{Op: op, Name: r.PathValue("name"), Node: r.PathValue("node"), Kind: r.PathValue("kind"), VMID: r.PathValue("vmid")}
	for _, v := range []string{q.Name, q.Node} {
		if v == "." || v == ".." {
			return q, false
		}
	}
	switch op {
	case "delay", "group-delay":
		p := r.URL.Query()
		target := p.Get("url")
		if target == "" {
			target = "https://www.gstatic.com/generate_204"
		}
		u, e := url.Parse(target)
		if e != nil || u.Host == "" || (u.Scheme != "https" && u.Scheme != "http") {
			return q, false
		}
		timeout := p.Get("timeout")
		if timeout == "" {
			timeout = "5000"
		}
		ms, e := strconv.Atoi(timeout)
		if e != nil || ms < 1 || ms > 30000 {
			return q, false
		}
		q.Query = url.Values{"url": {target}, "timeout": {timeout}}
	case "action", "select", "toggle", "config":
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 65536))
		if dec.Decode(&q.Body) != nil || len(q.Body) == 0 || dec.Decode(new(any)) != io.EOF {
			return q, false
		}
		if op != "config" && len(q.Body) != 1 {
			return q, false
		}
		switch op {
		case "action":
			act, _ := q.Body["action"].(string)
			id, e := strconv.ParseUint(q.VMID, 10, 32)
			return q, e == nil && id > 0 && (q.Kind == "qemu" || q.Kind == "lxc") && slices.Contains([]string{"start", "stop", "shutdown", "reboot", "suspend", "resume"}, act)
		case "select":
			s, _ := q.Body["name"].(string)
			return q, s != ""
		case "toggle":
			_, ok := q.Body["disabled"].(bool)
			return q, ok
		case "config":
			for k, v := range q.Body {
				switch k {
				case "mode", "log-level":
					s, ok := v.(string)
					if !ok || s == "" {
						return q, false
					}
				case "allow-lan", "ipv6":
					if _, ok := v.(bool); !ok {
						return q, false
					}
				case "tun":
					tun, ok := v.(model.Map)
					if !ok {
						return q, false
					}
					if b, exists := tun["enable"]; exists {
						if _, ok = b.(bool); !ok {
							return q, false
						}
					}
				default:
					return q, false
				}
			}
		}
	}
	return q, true
}
