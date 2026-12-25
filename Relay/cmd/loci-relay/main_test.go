package main

import (
	"bytes"
	"net/http/httptest"
	"strings"
	"testing"

	"loci-relay/internal/relay"
)

func TestKeygenProducesPrefixed256BitBase64URLKey(t *testing.T) {
	var out bytes.Buffer
	if err := cmdKeygen(&out); err != nil {
		t.Fatal(err)
	}
	key := strings.TrimSpace(out.String())
	if !strings.HasPrefix(key, "lrk_") || len(key) != 4+43 {
		t.Fatalf("expected lrk_ + 43-char base64url key, got %q (len=%d)", key, len(key))
	}
	masked := maskKey(key)
	if strings.Contains(masked, key[8:24]) {
		t.Fatalf("maskKey leaked middle bytes: %q", masked)
	}
}

func TestHealthCommandProbesLiveServer(t *testing.T) {
	srv := relay.NewServer(relay.Config{Version: "1.0.0-test"})
	ts := httptest.NewServer(srv)
	defer ts.Close()

	if err := cmdHealth([]string{"-url", ts.URL + "/healthz"}); err != nil {
		t.Fatalf("cmdHealth against healthy server failed: %v", err)
	}
	if err := cmdHealth([]string{"-url", ts.URL + "/nonexistent"}); err == nil {
		t.Fatal("expected cmdHealth against 404 endpoint to return error")
	}
}
