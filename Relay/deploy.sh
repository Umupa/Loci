#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

usage() {
  cat <<'EOF'
Usage:
  ./deploy.sh keygen                   Generate a new 256-bit LOCI_RELAY_KEY
  ./deploy.sh docker <domain> [key]    Generate .env and launch Docker Compose + Caddy Auto-TLS
  ./deploy.sh systemd [listen] [key]   Build & install loci-relay as a systemd service on Linux
  ./deploy.sh tune-bbr                 Apply Linux TCP BBR + high-throughput socket buffer sysctls
EOF
}

gen_key() {
  if command -v go >/dev/null 2>&1; then
    go run ./cmd/loci-relay keygen
  elif command -v openssl >/dev/null 2>&1; then
    printf 'lrk_%s\n' "$(openssl rand 32 | openssl base64 -A | tr '+/' '-_' | tr -d '=')"
  else
    echo "error: neither go nor openssl found to generate key" >&2
    exit 1
  fi
}

cmd="${1:-help}"
case "$cmd" in
  keygen)
    gen_key
    ;;

  docker)
    domain="${2:-}"
    if [ -z "$domain" ]; then
      echo "error: domain required (e.g. ./deploy.sh docker relay.example.com)" >&2
      exit 1
    fi
    key="${3:-$(gen_key)}"
    cat > .env <<EOF
LOCI_RELAY_DOMAIN=${domain}
LOCI_RELAY_KEY=${key}
LOCI_RELAY_WINDOW=16777216
LOCI_RELAY_MAX_CONNS=8192
EOF
    chmod 600 .env
    docker compose up -d --build
    cat <<EOF

loci-relay is live behind Caddy Auto-TLS!
  Relay URL (paste into Loci Settings > Remote):  wss://${domain}
  Registration Key:                               ${key}
  Health Check:                                   https://${domain}/healthz
EOF
    ;;

  systemd)
    listen="${2:-127.0.0.1:8787}"
    key="${3:-$(gen_key)}"
    echo "Building static loci-relay binary..."
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /tmp/loci-relay-bin ./cmd/loci-relay
    sudo install -m 0755 /tmp/loci-relay-bin /usr/local/bin/loci-relay
    rm -f /tmp/loci-relay-bin

    sudo mkdir -p /etc/loci-relay
    if [ ! -f /etc/loci-relay/relay.env ]; then
      sudo tee /etc/loci-relay/relay.env >/dev/null <<EOF
LOCI_RELAY_LISTEN=${listen}
LOCI_RELAY_KEY=${key}
LOCI_RELAY_WINDOW=16777216
LOCI_RELAY_TRUST_PROXY=true
EOF
      sudo chmod 0600 /etc/loci-relay/relay.env
      echo "Created /etc/loci-relay/relay.env with new key: ${key}"
    else
      echo "Preserved existing /etc/loci-relay/relay.env"
    fi

    sudo install -m 0644 loci-relay.service /etc/systemd/system/loci-relay.service
    sudo systemctl daemon-reload
    sudo systemctl enable --now loci-relay
    sudo systemctl status --no-pager loci-relay
    ;;

  tune-bbr)
    sudo tee /etc/sysctl.d/99-loci-relay.conf >/dev/null <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.ipv4.tcp_rmem = 4096 131072 33554432
net.ipv4.tcp_wmem = 4096 131072 33554432
net.ipv4.tcp_slow_start_after_idle = 0
EOF
    sudo sysctl --system
    echo "Applied TCP BBR + 32 MiB socket buffer sysctls."
    ;;

  *)
    usage
    ;;
esac
