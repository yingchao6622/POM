package api

import (
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	"pom/internal/model"
)

type subscriber struct {
	channels map[string]bool
	id       string
	events   chan model.Event
}

type Hub struct {
	mu      sync.Mutex
	clients map[*subscriber]*websocket.Conn
	closed  bool
}

func NewHub() *Hub { return &Hub{clients: map[*subscriber]*websocket.Conn{}} }

func (h *Hub) Publish(e model.Event) {
	h.mu.Lock()
	defer h.mu.Unlock()
	for s := range h.clients {
		if s.channels[e.Channel] && (s.id == "" || e.DeviceID == "" || e.DeviceID == s.id) {
			select {
			case s.events <- e:
			default:
			}
		}
	}
}

func (h *Hub) Close() {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.closed = true
	for _, c := range h.clients {
		c.Close()
	}
}

func (h *Hub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	ch := q.Get("channels")
	if ch == "" {
		ch = "overview,traffic,logs"
	}
	s := &subscriber{channels: map[string]bool{}, id: q.Get("device_id"), events: make(chan model.Event, 64)}
	for _, k := range strings.Split(ch, ",") {
		switch k {
		case "overview", "traffic", "logs":
			s.channels[k] = true
		default:
			bad(w)
			return
		}
	}
	u := websocket.Upgrader{
		HandshakeTimeout: 5 * time.Second,
		Error: func(w http.ResponseWriter, r *http.Request, status int, e error) {
			fail(w, status, "WS_ERROR", "websocket upgrade failed")
		},
	}
	c, e := u.Upgrade(w, r, nil)
	if e != nil {
		return
	}
	defer c.Close()
	h.mu.Lock()
	if h.closed {
		h.mu.Unlock()
		return
	}
	h.clients[s] = c
	h.mu.Unlock()
	defer func() { h.mu.Lock(); delete(h.clients, s); h.mu.Unlock() }()
	done := make(chan struct{})
	c.SetReadLimit(4096)
	c.SetReadDeadline(time.Now().Add(65 * time.Second))
	c.SetPongHandler(func(string) error { return c.SetReadDeadline(time.Now().Add(65 * time.Second)) })
	go func() {
		defer close(done)
		for {
			if _, _, e := c.ReadMessage(); e != nil {
				return
			}
		}
	}()
	ping := time.NewTicker(25 * time.Second)
	defer ping.Stop()
	for {
		select {
		case <-done:
			return
		case v := <-s.events:
			c.SetWriteDeadline(time.Now().Add(5 * time.Second))
			if c.WriteJSON(v) != nil {
				return
			}
		case <-ping.C:
			if c.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second)) != nil {
				return
			}
		}
	}
}
