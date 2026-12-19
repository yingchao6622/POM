package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"pom/internal/alert"
	"pom/internal/api"
	"pom/internal/collector"
	"pom/internal/config"
	"pom/internal/storage"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	path := flag.String("config", "config.yaml", "YAML configuration")
	flag.Parse()
	c, e := config.Load(*path)
	if e != nil {
		return e
	}
	db, e := storage.Open(c.Server.Database)
	if e != nil {
		return e
	}
	defer db.Close()
	ln, e := net.Listen("tcp", c.Server.Listen)
	if e != nil {
		return e
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	a := alert.New(c.Alerting, db)
	h := api.NewHub()
	m, e := collector.New(c, db, a, h.Publish)
	if e != nil {
		return e
	}
	srv := http.Server{
		Handler:           api.New(c.Server.Token, m, db, a, h),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      45 * time.Second,
		IdleTimeout:       90 * time.Second,
		BaseContext:       func(net.Listener) context.Context { return ctx },
	}
	var wg sync.WaitGroup
	for _, fn := range []func(context.Context){m.Run, a.Run, func(ctx context.Context) { db.Run(ctx, c.Retention) }} {
		wg.Add(1)
		go func() { defer wg.Done(); fn(ctx) }()
	}
	done := make(chan error, 1)
	go func() { done <- srv.Serve(ln) }()
	log.Printf("POM listening on %s demo=%t auth=%t", ln.Addr(), m.Demo(), c.Server.Token != "")
	select {
	case <-ctx.Done():
	case e = <-done:
		stop()
	}
	h.Close()
	shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdown); err != nil {
		srv.Close()
		e = err
	}
	wg.Wait()
	if errors.Is(e, http.ErrServerClosed) {
		return nil
	}
	return e
}
