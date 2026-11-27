#!/usr/bin/env bash
# Install the kube-prometheus-stack (Prometheus + Grafana + Alertmanager) into k3s.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${MONITORING_NAMESPACE:-monitoring}"
RELEASE="${MONITORING_RELEASE:-monitoring}"
VALUES_FILE="${VALUES_FILE:-$REPO_ROOT/monitoring/values.yaml}"
GRAFANA_PASSWORD="${GRAFANA_ADMIN_PASSWORD:-admin}"
CHART_VERSION="${KPS_CHART_VERSION:-}"

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

log() { printf '\n==> %s\n' "$*"; }

log "Checking cluster access"
kubectl cluster-info >/dev/null
kubectl get nodes

log "Adding Helm repositories"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo update prometheus-community >/dev/null

extra_args=()
if [[ -n "$CHART_VERSION" ]]; then
  extra_args+=(--version "$CHART_VERSION")
fi

log "Installing/upgrade kube-prometheus-stack (this can take several minutes)"
helm upgrade --install "$RELEASE" prometheus-community/kube-prometheus-stack \
  --namespace "$NAMESPACE" \
  --create-namespace \
  --values "$VALUES_FILE" \
  --set grafana.adminPassword="$GRAFANA_PASSWORD" \
  --wait \
  --timeout 15m \
  "${extra_args[@]}"

log "Verifying workloads"
kubectl -n "$NAMESPACE" get pods -o wide
kubectl -n "$NAMESPACE" get svc

cat <<EOF

Monitoring stack is ready.

  Grafana       http://localhost:30000      (admin / ${GRAFANA_PASSWORD})
  Prometheus    http://localhost:30090
  Alertmanager  http://localhost:30093

If these URLs are not reachable from your machine, run:
  $REPO_ROOT/scripts/port-forward.sh

For SRE exercises, see docs/SRE-EXERCISES.md
EOF
