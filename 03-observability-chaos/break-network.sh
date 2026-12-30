#!/usr/bin/env bash
set -euo pipefail

# break-network.sh
# Controlled, reversible fault injection using Linux tc (traffic control) & iptables.
# Designed to validate Prometheus alerts in alerts.yml:
#   - latency  -> triggers IngressLatencyP99High (>250ms)
#   - loss     -> triggers IngressUpstreamGatewayErrors (>2% 502/504)
#   - dns-drop -> triggers CoreDnsServfailSpike (>1 SERVFAIL/s)
#   - reset    -> restores normal networking state

INTERFACE="${INTERFACE:-eth0}"
ACTION="${1:-help}"

check_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: This script modifies network rules and must be run as root (sudo)." >&2
    exit 1
  fi
}

check_deps() {
  for bin in tc iptables ip; do
    if ! command -v "$bin" >/dev/null 2>&1; then
      echo "ERROR: Required tool '$bin' is not installed." >&2
      exit 1
    fi
  done
}

clean_tc() {
  # Delete root qdisc if present; ignore error if none exists
  tc qdisc del dev "$INTERFACE" root 2>/dev/null || true
}

clean_iptables() {
  # Remove DNS drop rules if present
  iptables -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
  iptables -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
}

reset_all() {
  echo "--> Clearing all injected network faults on $INTERFACE..."
  clean_tc
  clean_iptables
  echo "✓ Network returned to nominal state."
}

inject_latency() {
  local delay="${2:-300ms}"
  local jitter="${3:-20ms}"
  echo "--> Injecting ${delay} (±${jitter}) egress latency on $INTERFACE..."
  clean_tc
  tc qdisc add dev "$INTERFACE" root netem delay "$delay" "$jitter"
  echo "✓ Injected: target alert [IngressLatencyP99High]"
}

inject_loss() {
  local percent="${2:-15%}"
  echo "--> Injecting ${percent} packet loss on $INTERFACE..."
  clean_tc
  tc qdisc add dev "$INTERFACE" root netem loss "$percent"
  echo "✓ Injected: target alert [IngressUpstreamGatewayErrors]"
}

inject_dns_drop() {
  echo "--> Blocking outbound DNS (UDP/TCP port 53)..."
  clean_iptables
  iptables -A OUTPUT -p udp --dport 53 -j DROP
  iptables -A OUTPUT -p tcp --dport 53 -j DROP
  echo "✓ Injected: target alert [CoreDnsServfailSpike]"
}

status() {
  echo "=== Active Traffic Control on $INTERFACE ==="
  tc qdisc show dev "$INTERFACE"
  echo ""
  echo "=== Active DNS Drop Rules (iptables OUTPUT) ==="
  iptables -L OUTPUT -v -n | grep -E "dpt:53" || echo "No active DNS drops."
}

usage() {
  cat <<EOF
Usage: sudo ./break-network.sh <command> [args]

Commands:
  latency [delay] [jitter]  Add latency (default: 300ms 20ms)
  loss [percent]            Add packet loss (default: 15%)
  dns-drop                  Block outgoing DNS resolution (port 53)
  status                    Show active network rules on interface
  reset                     Remove all injected faults and restore defaults

Environment Variables:
  INTERFACE                 Network interface to target (default: eth0)

Examples:
  sudo ./break-network.sh latency 350ms 25ms
  sudo ./break-network.sh loss 20%
  sudo ./break-network.sh dns-drop
  sudo ./break-network.sh reset
EOF
}

check_root
check_deps

case "$ACTION" in
  latency)
    inject_latency "$@"
    ;;
  loss)
    inject_loss "$@"
    ;;
  dns-drop)
    inject_dns_drop
    ;;
  status)
    status
    ;;
  reset)
    reset_all
    ;;
  help|--help|-h)
    usage
    ;;
  *)
    echo "Unknown command: $ACTION" >&2
    usage >&2
    exit 1
    ;;
esac
