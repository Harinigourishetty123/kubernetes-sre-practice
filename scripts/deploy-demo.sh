#!/usr/bin/env bash
# Deploy a small instrumented app + ServiceMonitor + alerts + Grafana dashboard
# so the monitoring stack has something realistic to observe.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

log() { printf '\n==> %s\n' "$*"; }

log "Applying demo workload and monitoring objects"
kubectl apply -f "$REPO_ROOT/monitoring/demo-app.yaml"

log "Waiting for the demo app"
kubectl -n sre-demo rollout status deploy/demo-app --timeout=180s

log "Waiting for Prometheus to pick up the ServiceMonitor and rules"
for _ in $(seq 1 30); do
  count="$(curl -s --max-time 5 'http://localhost:30090/api/v1/targets' \
    | python3 -c 'import json,sys; print(sum(1 for t in json.load(sys.stdin)["data"]["activeTargets"] if t["labels"].get("job")=="demo-app"))' 2>/dev/null || echo 0)"
  [[ "$count" -ge 2 ]] && break
  sleep 5
done

log "Demo targets seen by Prometheus"
curl -s --max-time 10 'http://localhost:30090/api/v1/targets' \
  | python3 -c '
import json, sys
data = json.load(sys.stdin)["data"]["activeTargets"]
for t in data:
    if t["labels"].get("job") == "demo-app":
        print("  {:<4}  {}".format(t["health"], t["scrapeUrl"]))
'

cat <<EOF

Generate some load / errors:
  kubectl -n sre-demo port-forward svc/demo-app 8080:80 &
  for i in \$(seq 1 20); do curl -s http://localhost:8080/ >/dev/null; done
  for i in \$(seq 1 10); do curl -s -o /dev/null http://localhost:8080/fail; done

Then open Grafana -> "SRE Practice / Demo App" at http://localhost:30000
EOF
