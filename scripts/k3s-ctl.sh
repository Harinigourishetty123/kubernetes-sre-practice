#!/usr/bin/env bash
# Lifecycle helper for a k3s server running without systemd (devcontainers,
# Docker-in-Docker, CI runners). Uses setsid so k3s survives the calling shell.
set -euo pipefail

K3S_BIN="${K3S_BIN:-/usr/local/bin/k3s}"
KILLALL_BIN="${KILLALL_BIN:-/usr/local/bin/k3s-killall.sh}"
CONFIG_FILE="${K3S_CONFIG_FILE:-/etc/default/k3s-sre-practice}"
LOG_FILE="${K3S_LOG_FILE:-/var/log/k3s/k3s.log}"
PID_FILE="${K3S_PID_FILE:-/var/run/k3s-sre-practice.pid}"

DEFAULT_ARGS="server --disable=traefik --disable=servicelb --write-kubeconfig-mode=644 --node-name=sre-practice --snapshotter=fuse-overlayfs"

if [[ -f "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi
K3S_ARGS="${K3S_ARGS:-$DEFAULT_ARGS}"

require_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    exec sudo -E "$0" "$@"
  fi
}

is_running() {
  pgrep -f "^${K3S_BIN} server( |$)" >/dev/null 2>&1
}

start() {
  if is_running; then
    echo "k3s is already running (pid: $(pgrep -f "^${K3S_BIN} server( |$)" | tr '\n' ' '))"
    return 0
  fi
  mkdir -p "$(dirname "$LOG_FILE")"
  # shellcheck disable=SC2086
  setsid "$K3S_BIN" $K3S_ARGS >"$LOG_FILE" 2>&1 </dev/null &
  echo "$!" >"$PID_FILE"
  echo "Starting k3s (pid $(cat "$PID_FILE"))..."

  for _ in $(seq 1 90); do
    if "$K3S_BIN" kubectl get nodes >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done
  "$K3S_BIN" kubectl wait --for=condition=Ready node --all --timeout=180s >/dev/null
  echo "k3s is Ready. Log: $LOG_FILE"
}

stop() {
  if ! is_running; then
    echo "k3s is not running"
    rm -f "$PID_FILE"
    return 0
  fi
  if [[ -x "$KILLALL_BIN" ]]; then
    "$KILLALL_BIN" >/dev/null 2>&1 || true
  else
    pkill -TERM -f "^${K3S_BIN} server( |$)" || true
  fi
  for _ in $(seq 1 30); do
    is_running || break
    sleep 1
  done
  rm -f "$PID_FILE"
  echo "k3s stopped"
}

status() {
  if is_running; then
    echo "k3s: running"
    ps -o pid,etime,args -p "$(pgrep -f "^${K3S_BIN} server( |$)" | head -1)"
  else
    echo "k3s: stopped"
  fi
  echo
  "$K3S_BIN" kubectl get nodes -o wide 2>/dev/null || echo "(API server unreachable)"
  echo
  "$K3S_BIN" kubectl get pods -A 2>/dev/null || true
}

usage() {
  cat <<EOF
Usage: $(basename "$0") {start|stop|restart|status|logs}

  start    Start the k3s server in the background (detached)
  stop     Stop k3s and clean up CNI/iptables state
  restart  stop + start
  status   Show process, node and pod status
  logs     Follow the k3s server log ($LOG_FILE)
EOF
}

require_root "$@"
case "${1:-status}" in
  start) start ;;
  stop) stop ;;
  restart) stop; start ;;
  status) status ;;
  logs) tail -f "$LOG_FILE" ;;
  *) usage; exit 1 ;;
esac
