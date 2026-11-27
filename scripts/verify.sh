#!/usr/bin/env bash
# Smoke-check the whole lab: k3s, monitoring stack and demo app.
set -uo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
fail=0

check() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    printf '  PASS  %s\n' "$label"
  else
    printf '  FAIL  %s\n' "$label"
    fail=1
  fi
}

echo "k3s"
check "API server reachable" kubectl cluster-info
check "node Ready" kubectl wait --for=condition=Ready node --all --timeout=10s
check "system pods running" kubectl -n kube-system get pods --field-selector=status.phase=Running

echo "Monitoring"
check "monitoring pods running" kubectl -n monitoring get pods --field-selector=status.phase=Running
check "Prometheus PVC bound" bash -c "kubectl -n monitoring get pvc -o jsonpath='{.items[0].status.phase}' | grep -q Bound"
check "Grafana API" bash -c "curl -sf --max-time 5 -u admin:admin http://localhost:30000/api/health"
check "Prometheus API" bash -c "curl -sf --max-time 5 http://localhost:30090/-/ready"
check "Alertmanager API" bash -c "curl -sf --max-time 5 http://localhost:30093/-/ready"

echo "Demo workload"
check "demo app running" kubectl -n sre-demo get pods --field-selector=status.phase=Running
check "demo targets scraped" bash -c "curl -s --max-time 5 http://localhost:30090/api/v1/targets | python3 -c 'import json,sys; assert sum(1 for t in json.load(sys.stdin)[\"data\"][\"activeTargets\"] if t[\"labels\"].get(\"job\")==\"demo-app\") >= 2'"
check "demo dashboard loaded" bash -c "curl -sf --max-time 5 -u admin:admin http://localhost:30000/api/dashboards/uid/sre-demo-app"

if [[ "$fail" -eq 0 ]]; then
  echo
  echo "All checks passed."
else
  echo
  echo "Some checks failed — see docs/SRE-EXERCISES.md for troubleshooting."
fi
exit "$fail"
