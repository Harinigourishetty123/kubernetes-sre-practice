# SRE Labs

```
[1 Explore] ▸ [2 Incident] ▸ [3 Discovery] ▸ [4 PromQL] ▸ [5 HPA]
[6 Rules]   ▸ [7 Chaos]    ▸ [8 Storage]  ▸ [9 Debug] ▸ [10 Reset]
```

Before: `./scripts/verify.sh` → all ✅

---

## 1 · Explore

**See:** 15 green targets · 29 dashboards

```
Browser
  http://localhost:30090  → Status → Targets
  http://localhost:30000  → Dashboards
```

**Ask:** cluster CPU? top memory pod? targets `up`?

---

## 2 · Incident

```
curl /     ─► requests_total++
curl /fail ─► errors_total++ ─► rule (1m) ─► DemoAppErrors FIRING ─► Alertmanager
```

```bash
kubectl -n sre-demo port-forward svc/demo-app 8080:80 &
for i in $(seq 1 40); do curl -s http://localhost:8080/ >/dev/null; done
for i in $(seq 1 20); do curl -s -o /dev/null http://localhost:8080/fail; done
```

```bash
curl -s http://localhost:30090/api/v1/alerts \
 | python3 -c 'import json,sys;[print(a["labels"]["alertname"],a["state"]) for a in json.load(sys.stdin)["data"]["alerts"] if "DemoApp" in a["labels"]["alertname"]]'
```

**See:** `inactive → pending → firing` · then silence it in Alertmanager.

---

## 3 · Discovery

```
scale 2→4  ─► 4 pods ─► ServiceMonitor ─► 4 targets
delete pod ─► DOWN ──► new pod ────────► UP
```

```bash
kubectl -n sre-demo scale deploy/demo-app --replicas=4
kubectl -n sre-demo delete pod -l app=demo-app --field-selector=status.phase=Running --limit=1
kubectl -n sre-demo get pods -w
kubectl -n sre-demo scale deploy/demo-app --replicas=2
```

---

## 4 · PromQL

Paste in Prometheus → **Graph**:

```promql
sum(rate(demo_requests_total[1m]))
sum by (pod) (rate(demo_requests_total[1m]))
100 * sum(rate(demo_errors_total[5m])) / clamp_min(sum(rate(demo_requests_total[5m])), 0.001)
up{job="demo-app"}
topk(5, sum by (pod,namespace) (container_memory_working_set_bytes{container!=""}))
```

---

## 5 · HPA

```
load ─► CPU ↑ ─► metrics-server ─► HPA ─► replicas 2→5 ─► CPU ↓
```

```bash
kubectl apply -f monitoring/demo-hpa.yaml
kubectl -n sre-demo port-forward svc/demo-app 8080:80 &   # if not already running
seq 1 300 | xargs -P10 -I{} curl -s http://localhost:8080/ >/dev/null
kubectl -n sre-demo get hpa -w
kubectl -n sre-demo delete hpa demo-app
```

---

## 6 · Rules

```bash
# edit threshold in monitoring/demo-app.yaml, then:
./scripts/deploy-demo.sh
curl -s http://localhost:30090/api/v1/rules | python3 -m json.tool | grep -A3 DemoApp
```

**See:** Operator reloads rules — no restart.

---

## 7 · Chaos

```bash
kubectl -n monitoring delete pod -l app.kubernetes.io/name=prometheus-node-exporter
kubectl -n monitoring get pods -l app.kubernetes.io/name=prometheus-node-exporter -w
```

**See:** `node-exporter` target DOWN → UP.

---

## 8 · Storage

```bash
kubectl -n monitoring get pvc
kubectl -n monitoring exec prometheus-monitoring-kube-prometheus-prometheus-0 \
  -c prometheus -- du -sh /prometheus
```

```promql
prometheus_tsdb_head_series
prometheus_tsdb_lowest_timestamp
```

---

## 9 · Debug

| Need | Command |
| --- | --- |
| Recent events | `kubectl get events -A --sort-by=.lastTimestamp \| tail -30` |
| Node health | `kubectl describe node sre-practice` |
| Grafana logs | `kubectl -n monitoring logs -l app.kubernetes.io/name=grafana --tail=50` |
| Operator logs | `kubectl -n monitoring logs deploy/monitoring-kube-prometheus-operator --tail=50` |
| k3s logs | `./scripts/k3s-ctl.sh logs` |
| Full check | `./scripts/verify.sh` |

---

## 10 · Reset

```bash
helm uninstall monitoring -n monitoring || true
kubectl delete namespace sre-demo monitoring
./scripts/install-monitoring.sh
./scripts/deploy-demo.sh
```
