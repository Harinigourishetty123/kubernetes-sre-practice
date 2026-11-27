# Kubernetes SRE Practice Lab

```
Browser
  │  :30000         :30090           :30093
  ▼                 ▼                 ▼
┌─────────┐     ┌───────────┐     ┌─────────────┐
│ Grafana │────►│Prometheus │────►│ Alertmanager│
└─────────┘     └─────┬─────┘     └─────────────┘
                     │ scrape / 30s
       ┌─────────────┼─────────────┐
       ▼             ▼             ▼
┌──────────┐   ┌────────────┐   ┌──────────┐
│node-expr │   │ kube-state │   │ demo-app │
│  :9100   │   │   :8080    │   │  :8080   │
└──────────┘   └────────────┘   └──────────┘

All of it runs on k3s node: sre-practice
Also scraped: apiserver · kubelet · coredns · Grafana (15 targets)
```

## Open it

| URL | What | Login |
| --- | --- | --- |
| http://localhost:30000 | Grafana | `admin` / `admin` |
| http://localhost:30090 | Prometheus | — |
| http://localhost:30093 | Alertmanager | — |

URLs not loading? `./scripts/port-forward.sh start`

## Do it

```bash
./scripts/verify.sh         # all green
```

```
setup-k3s.sh → install-monitoring.sh → deploy-demo.sh → verify.sh
```
_Already done. Re-run to rebuild._

## From zero — every command

> Already applied here. Shown so a new user can see exactly what each script does.

### 1 · Prerequisites

```bash
sudo -n true                         # passwordless sudo
command -v curl helm kubectl         # required CLIs
sudo apt-get update -qq
sudo apt-get install -y -qq fuse-overlayfs   # nested overlayfs fails here
```

### 2 · Install k3s binary (no systemd start)

```bash
curl -sfL https://get.k3s.io -o /tmp/k3s-install.sh
sudo env INSTALL_K3S_VERSION=v1.37.2+k3s1 \
         INSTALL_K3S_SKIP_START=true \
         INSTALL_K3S_SKIP_ENABLE=true \
         sh /tmp/k3s-install.sh
```

### 3 · Start k3s detached

```bash
sudo setsid /usr/local/bin/k3s server \
  --disable=traefik \
  --disable=servicelb \
  --write-kubeconfig-mode=644 \
  --node-name=sre-practice \
  --snapshotter=fuse-overlayfs \
  >/var/log/k3s/k3s.log 2>&1 </dev/null &

sudo /usr/local/bin/k3s kubectl wait --for=condition=Ready node --all --timeout=180s
```

### 4 · Enable `kubectl` for your user

```bash
mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown "$USER":"$(id -gn)" ~/.kube/config
chmod 600 ~/.kube/config
kubectl get nodes -o wide            # node should be Ready
```

### 5 · Install Prometheus + Grafana

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update prometheus-community

helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace \
  --values monitoring/values.yaml \
  --set grafana.adminPassword=admin \
  --wait --timeout 15m

kubectl -n monitoring get pods
```

### 6 · Deploy the practice app

```bash
kubectl apply -f monitoring/demo-app.yaml
kubectl -n sre-demo rollout status deploy/demo-app --timeout=180s
kubectl -n monitoring get servicemonitor,prometheusrule
```

### 7 · Access + check

```bash
./scripts/port-forward.sh start      # optional; NodePorts already work
./scripts/verify.sh                  # all green
```

```bash
# same thing, manually (3 separate background processes)
kubectl -n monitoring port-forward svc/monitoring-grafana                 30000:80   --address 0.0.0.0 &
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 30090:9090 --address 0.0.0.0 &
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 30093:9093 --address 0.0.0.0 &
```

### Script ↔ command map

| Script | Runs steps |
| --- | --- |
| `setup-k3s.sh` | 1 – 4 |
| `install-monitoring.sh` | 5 |
| `deploy-demo.sh` | 6 |
| `verify.sh` | 7 |

## Everyday commands

| Want | Run |
| --- | --- |
| Cluster health | `kubectl get nodes -o wide` |
| All pods | `kubectl get pods -A` |
| k3s status / logs | `./scripts/k3s-ctl.sh status` / `logs` |
| Helm releases | `helm -n monitoring list` |
| Monitoring objects | `kubectl -n monitoring get servicemonitor,prometheusrule` |
| Full check | `./scripts/verify.sh` |

## Script map

```
scripts/
 ├─ setup-k3s.sh........... (re)install k3s
 ├─ k3s-ctl.sh............. start | stop | restart | status | logs
 ├─ install-monitoring.sh.. Helm: Prometheus + Grafana + Alertmanager
 ├─ deploy-demo.sh......... demo app + ServiceMonitor + alerts + dashboard
 ├─ port-forward.sh........ fallback UI access
 └─ verify.sh.............. 11-point smoke check
```

## Lab notes

- **No systemd here** → k3s runs detached via `k3s-ctl.sh`, logs in `/var/log/k3s/k3s.log`.
- **Nested overlayfs fails** → containerd uses `fuse-overlayfs`.
- **No Traefik / ServiceLB** → UIs use NodePorts.

## If something breaks

| Symptom | Fix |
| --- | --- |
| UI won't load | `./scripts/port-forward.sh start` |
| k3s gone after restart | `./scripts/k3s-ctl.sh start` |
| Pods stuck `ContainerCreating` | `./scripts/k3s-ctl.sh logs` |
| Anything else | `./scripts/verify.sh` |

## Next

👉 **[10 short, hands-on labs](docs/SRE-EXERCISES.md)**

_Lab-only credentials and dashboards — do not expose publicly._
