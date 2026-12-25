package main

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"loci-relay/internal/relay"
	"loci-relay/internal/ws"
)

var version = "1.0.0"

const usageText = `loci-relay — High-performance self-hosted relay server for Loci.

Usage:
  loci-relay [run] [flags]    Start the relay server
  loci-relay keygen           Generate a 256-bit registration key (lrk_...)
  loci-relay health [flags]   Probe local /healthz (for container healthchecks)
  loci-relay version          Print version

Environment variables (overridden by flags):
  LOCI_RELAY_LISTEN           Listen address (default ":8787", falls back to PORT)
  LOCI_RELAY_KEY / RELAY_KEY  Agent registration key (recommended for public hosts)
  LOCI_RELAY_WINDOW           Per-stream credit window in bytes (default 16777216)
  LOCI_RELAY_MAX_CONNS        Max concurrent sockets (default 8192)
  LOCI_RELAY_RATE_PER_MIN     Max new sockets/minute per client IP (default 600)
  LOCI_RELAY_TRUST_PROXY      Trust X-Forwarded-For / X-Real-IP ("true" or "1")
  LOCI_RELAY_TLS_CERT         Path to TLS certificate PEM (optional when behind Caddy)
  LOCI_RELAY_TLS_KEY          Path to TLS private key PEM
`

func main() {
	args := os.Args[1:]
	if len(args) > 0 {
		switch args[0] {
		case "keygen":
			if err := cmdKeygen(os.Stdout); err != nil {
				fmt.Fprintln(os.Stderr, "loci-relay keygen:", err)
				os.Exit(1)
			}
			return
		case "health":
			if err := cmdHealth(args[1:]); err != nil {
				fmt.Fprintln(os.Stderr, "loci-relay health:", err)
				os.Exit(1)
			}
			return
		case "version", "--version", "-v":
			fmt.Println(version)
			return
		case "help", "--help", "-h":
			fmt.Print(usageText)
			return
		case "run":
			args = args[1:]
		}
	}
	if err := cmdRun(args); err != nil {
		fmt.Fprintln(os.Stderr, "loci-relay:", err)
		os.Exit(1)
	}
}

func cmdKeygen(out io.Writer) error {
	var raw [32]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return err
	}
	fmt.Fprintf(out, "lrk_%s\n", base64.RawURLEncoding.EncodeToString(raw[:]))
	return nil
}

func cmdHealth(args []string) error {
	fs := flag.NewFlagSet("health", flag.ContinueOnError)
	defaultListen := envFirst(":8787", "LOCI_RELAY_LISTEN")
	if p := os.Getenv("PORT"); p != "" && os.Getenv("LOCI_RELAY_LISTEN") == "" {
		defaultListen = ":" + p
	}
	defaultURL := "http://127.0.0.1" + normalizePortOnly(defaultListen) + "/healthz"
	target := fs.String("url", defaultURL, "healthz endpoint URL")
	timeout := fs.Duration("timeout", 3*time.Second, "probe timeout")
	if err := fs.Parse(args); err != nil {
		return err
	}

	client := &http.Client{Timeout: *timeout}
	resp, err := client.Get(*target)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("unexpected HTTP status %d", resp.StatusCode)
	}
	var report struct {
		Status string `json:"status"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&report); err != nil {
		return err
	}
	if report.Status != "ok" {
		return fmt.Errorf("unhealthy status %q", report.Status)
	}
	return nil
}

func normalizePortOnly(listen string) string {
	_, port, err := net.SplitHostPort(listen)
	if err != nil {
		if strings.HasPrefix(listen, ":") {
			return listen
		}
		return ":8787"
	}
	return ":" + port
}

func cmdRun(args []string) error {
	defaultListen := envFirst(":8787", "LOCI_RELAY_LISTEN")
	if defaultListen == ":8787" {
		if p := strings.TrimSpace(os.Getenv("PORT")); p != "" {
			defaultListen = ":" + p
		}
	}
	defaultKey := envFirst("", "LOCI_RELAY_KEY", "RELAY_KEY")
	defaultWindow := envInt(relay.DefaultStreamWindow, "LOCI_RELAY_WINDOW")
	defaultMaxConns := envInt(8192, "LOCI_RELAY_MAX_CONNS")
	defaultRate := envInt(600, "LOCI_RELAY_RATE_PER_MIN")
	defaultTrustProxy := envBool("LOCI_RELAY_TRUST_PROXY")

	fs := flag.NewFlagSet("run", flag.ContinueOnError)
	listen := fs.String("listen", defaultListen, "TCP listen address")
	key := fs.String("key", defaultKey, "Agent registration key")
	window := fs.Int("window", defaultWindow, "Per-stream window size in bytes (protocol 3)")
	maxConns := fs.Int("max-conns", defaultMaxConns, "Maximum concurrent connections")
	ratePerMin := fs.Int("rate", defaultRate, "Maximum new connections per minute per IP")
	trustProxy := fs.Bool("trust-proxy", defaultTrustProxy, "Read client IP from X-Forwarded-For / X-Real-IP")
	tlsCert := fs.String("tls-cert", os.Getenv("LOCI_RELAY_TLS_CERT"), "TLS certificate file path")
	tlsKey := fs.String("tls-key", os.Getenv("LOCI_RELAY_TLS_KEY"), "TLS private key file path")
	if err := fs.Parse(args); err != nil {
		return err
	}

	logger := log.New(os.Stderr, "", log.LstdFlags)
	srv := relay.NewServer(relay.Config{
		Version:              version,
		RegistrationKey:      *key,
		StreamWindow:         *window,
		MaxConnections:       *maxConns,
		ConnectionsPerMinute: *ratePerMin,
		ClientAddress:        makeAddressExtractor(*trustProxy),
	})

	// Discard net/http's default error logger so client IP addresses are never written to logs.
	quietLog := log.New(io.Discard, "", 0)
	var protocols http.Protocols
	protocols.SetHTTP1(true)
	httpSrv := &http.Server{
		Addr:              *listen,
		Handler:           srv,
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       60 * time.Second,
		ErrorLog:          quietLog,
		Protocols:         &protocols,
	}

	useTLS := *tlsCert != "" || *tlsKey != ""
	if useTLS {
		if *tlsCert == "" || *tlsKey == "" {
			return errors.New("both -tls-cert and -tls-key are required when enabling direct TLS")
		}
		cert, err := tls.LoadX509KeyPair(*tlsCert, *tlsKey)
		if err != nil {
			return fmt.Errorf("load TLS keypair: %w", err)
		}
		httpSrv.TLSConfig = &tls.Config{
			Certificates: []tls.Certificate{cert},
			MinVersion:   tls.VersionTLS12,
			NextProtos:   []string{"http/1.1"},
		}
	}

	rawLn, err := net.Listen("tcp", *listen)
	if err != nil {
		return err
	}
	ln := tcpNoDelayListener{rawLn.(*net.TCPListener)}

	scheme := "ws"
	if useTLS {
		scheme = "wss"
	}
	logger.Printf("loci-relay %s listening on %s (%s, proto=3, window=%d MiB, key=%s)",
		version, ln.Addr().String(), scheme, (*window)>>20, maskKey(*key))
	if *key == "" && !isLoopbackAddr(*listen) {
		logger.Printf("warning: LOCI_RELAY_KEY is unset; run `loci-relay keygen` to restrict host registration")
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() {
		if useTLS {
			errCh <- httpSrv.ServeTLS(ln, "", "")
		} else {
			errCh <- httpSrv.Serve(ln)
		}
	}()

	select {
	case err := <-errCh:
		if errors.Is(err, http.ErrServerClosed) {
			return nil
		}
		return err
	case <-ctx.Done():
	}

	logger.Printf("shutting down gracefully...")
	drainCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	srv.Shutdown(drainCtx)
	_ = httpSrv.Shutdown(drainCtx)
	return nil
}

type tcpNoDelayListener struct {
	*net.TCPListener
}

func (ln tcpNoDelayListener) Accept() (net.Conn, error) {
	tc, err := ln.AcceptTCP()
	if err != nil {
		return nil, err
	}
	ws.TuneTCP(tc)
	return tc, nil
}

func makeAddressExtractor(trustProxy bool) func(*http.Request) string {
	return func(req *http.Request) string {
		if trustProxy {
			if xff := req.Header.Get("X-Forwarded-For"); xff != "" {
				first, _, _ := strings.Cut(xff, ",")
				if ip := strings.TrimSpace(first); ip != "" {
					return ip
				}
			}
			if xri := strings.TrimSpace(req.Header.Get("X-Real-IP")); xri != "" {
				return xri
			}
		}
		host, _, err := net.SplitHostPort(req.RemoteAddr)
		if err != nil {
			return req.RemoteAddr
		}
		return host
	}
}

func maskKey(k string) string {
	if k == "" {
		return "none (open)"
	}
	if len(k) <= 8 {
		return "set (masked)"
	}
	return k[:4] + "…" + k[len(k)-4:]
}

func isLoopbackAddr(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return false
	}
	return host == "127.0.0.1" || host == "::1" || host == "localhost"
}

func envFirst(fallback string, names ...string) string {
	for _, n := range names {
		if v := strings.TrimSpace(os.Getenv(n)); v != "" {
			return v
		}
	}
	return fallback
}

func envInt(fallback int, name string) int {
	v := strings.TrimSpace(os.Getenv(name))
	if v == "" {
		return fallback
	}
	n, err := strconv.Atoi(v)
	if err != nil || n <= 0 {
		return fallback
	}
	return n
}

func envBool(name string) bool {
	switch strings.ToLower(strings.TrimSpace(os.Getenv(name))) {
	case "1", "true", "yes", "on":
		return true
	default:
		return false
	}
}
