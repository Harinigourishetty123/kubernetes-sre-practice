#!/usr/bin/env bash
# Fallback access to the monitoring UIs when NodePorts are not forwarded by
# the devcontainer. Usage: port-forward.sh {start|stop|status}
set -euo pipefail

NAMESPACE="${MONITORING_NAMESPACE:-monitoring}"
PID_DIR="${PORT_FORWARD_PID_DIR:-$HOME/.local/run/sre-practice}"
LOG_DIR="${PORT_FORWARD_LOG_DIR:-$HOME/.local/log/sre-practice}"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

# name | local port | remote port | label selector
FORWARDS=(
  "grafana|30000|80|app.kubernetes.io/name=grafana"
  "prometheus|30090|9090|app=kube-prometheus-stack-prometheus"
  "alertmanager|30093|9093|app=kube-prometheus-stack-alertmanager"
)

service_for() {
  kubectl -n "$NAMESPACE" get svc -l "$1" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null
}

start() {
  mkdir -p "$PID_DIR" "$LOG_DIR"
  for entry in "${FORWARDS[@]}"; do
    IFS='|' read -r name local_port remote_port selector <<<"$entry"
    local pid_file="$PID_DIR/$name.pid"
    if [[ -f "$pid_file" ]] && kill -0 "$(cat "$pid_file")" 2>/dev/null; then
      echo "$name: already forwarding"
      continue
    fi
    local svc
    svc="$(service_for "$selector")"
    if [[ -z "$svc" ]]; then
      echo "$name: service not found in namespace $NAMESPACE (is the stack installed?)" >&2
      continue
    fi
    setsid kubectl -n "$NAMESPACE" port-forward "svc/$svc" \
      "${local_port}:${remote_port}" --address 0.0.0.0 \
      >"$LOG_DIR/$name.log" 2>&1 </dev/null &
    echo "$!" >"$pid_file"
    echo "$name: http://localhost:$local_port -> svc/$svc:$remote_port"
  done
}

stop() {
  for entry in "${FORWARDS[@]}"; do
    IFS='|' read -r name _ _ _ <<<"$entry"
    local pid_file="$PID_DIR/$name.pid"
    if [[ -f "$pid_file" ]]; then
      kill "$(cat "$pid_file")" 2>/dev/null || true
      rm -f "$pid_file"
      echo "$name: stopped"
    fi
  done
}

status() {
  for entry in "${FORWARDS[@]}"; do
    IFS='|' read -r name local_port _ _ <<<"$entry"
    local pid_file="$PID_DIR/$name.pid"
    if [[ -f "$pid_file" ]] && kill -0 "$(cat "$pid_file")" 2>/dev/null; then
      echo "$name: running on http://localhost:$local_port"
    else
      echo "$name: stopped"
    fi
  done
}

case "${1:-status}" in
  start) start ;;
  stop) stop ;;
  status) status ;;
  *) echo "Usage: $(basename "$0") {start|stop|status}" >&2; exit 1 ;;
esac
