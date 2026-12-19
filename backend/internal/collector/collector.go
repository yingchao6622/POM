package collector

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/gorilla/websocket"

	"pom/internal/config"
	"pom/internal/model"
)

type M = model.Map
type Command struct {
	Op, Name, Node, Kind, VMID string
	Body                       M
	Query                      url.Values
}

type Adapter interface {
	Poll(context.Context) (any, error)
	Do(context.Context, Command) (any, error)
}

var ErrMissing = errors.New("resource not found")
var ErrInvalid = errors.New("invalid command")

type remote struct {
	config.Device
	client *http.Client
	dial   websocket.Dialer
	auth   string
}

func newRemote(d config.Device) *remote {
	tc := &tls.Config{InsecureSkipVerify: d.Insecure}
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.TLSClientConfig = tc
	r := &remote{
		Device: d,
		client: &http.Client{
			Transport:     tr,
			Timeout:       35 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
		dial: websocket.Dialer{TLSClientConfig: tc, HandshakeTimeout: 4 * time.Second},
	}
	r.URL = strings.TrimRight(d.URL, "/")
	switch d.Type {
	case "pve":
		r.auth = "PVEAPIToken=" + strings.TrimPrefix(d.Token, "PVEAPIToken=")
	case "truenas":
		r.auth = "Bearer " + d.APIKey
	case "openclash":
		if d.Token != "" {
			r.auth = "Bearer " + d.Token
		}
	}
	return r
}

func (r *remote) Do(context.Context, Command) (any, error) { return nil, ErrInvalid }

func (r *remote) ws(ctx context.Context, path string) (*websocket.Conn, error) {
	h := http.Header{}
	if r.auth != "" && r.Type == "openclash" {
		h.Set("Authorization", r.auth)
	}
	c, _, e := r.dial.DialContext(ctx, "ws"+strings.TrimPrefix(r.URL, "http")+path, h)
	if e == nil {
		c.SetReadLimit(32 << 20)
	}
	return c, e
}

func (r *remote) request(ctx context.Context, method, path string, body any) (any, error) {
	var buf bytes.Buffer
	if body != nil {
		if e := json.NewEncoder(&buf).Encode(body); e != nil {
			return nil, e
		}
	}
	req, e := http.NewRequestWithContext(ctx, method, r.URL+path, &buf)
	if e != nil {
		return nil, e
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if r.auth != "" {
		req.Header.Set("Authorization", r.auth)
	}
	if r.Type == "mikrotik" {
		req.SetBasicAuth(r.Username, r.Password)
	}
	res, e := r.client.Do(req)
	if e != nil {
		return nil, errors.New("device request failed")
	}
	defer res.Body.Close()
	if res.StatusCode/100 != 2 {
		return nil, fmt.Errorf("device HTTP %d", res.StatusCode)
	}
	var v any
	dec := json.NewDecoder(io.LimitReader(res.Body, 64<<20))
	dec.UseNumber()
	e = dec.Decode(&v)
	if e == io.EOF && method != "GET" {
		return M{}, nil
	}
	if e != nil {
		return nil, errors.New("invalid device response")
	}
	return v, nil
}

func (r *remote) get(ctx context.Context, path string) (any, error) {
	return r.request(ctx, "GET", path, nil)
}

func obj(v any) M { x, _ := v.(M); return x }

func arr(v any) []any { x, _ := v.([]any); return x }

func str(v any) string {
	if v == nil {
		return ""
	}
	return fmt.Sprint(v)
}

func num(v any) float64 {
	x, e := strconv.ParseFloat(str(v), 64)
	if e != nil || math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}

func integer(v any) int64 {
	if x, e := strconv.ParseInt(str(v), 10, 64); e == nil {
		return x
	}
	return int64(num(v))
}

func yes(v any) bool { return str(v) == "true" || str(v) == "yes" || str(v) == "1" }

func pct(v, total int64) float64 {
	if total <= 0 {
		return 0
	}
	return float64(v) * 100 / float64(total)
}

func esc(s string) string { return url.PathEscape(s) }

func rate(v, old int64, seconds float64) float64 {
	if seconds <= 0 || v < old {
		return 0
	}
	return float64(v-old) / seconds
}
