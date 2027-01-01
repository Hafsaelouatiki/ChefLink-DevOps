#!/bin/bash

set -euo pipefail

umask 077

WORK=$(mktemp -d)

trap 'rm -rf "$WORK"' EXIT

k() {
    k3s kubectl "$@"
}

echo "===== SOURCE CODE ====="

git clone --quiet \
    https://github.com/Hafsaelouatiki/ChefLink-DevOps.git \
    "$WORK/repo"

cd "$WORK/repo"

git checkout --quiet "__SHA__"

echo "===== NAMESPACE MONITORING ====="

k create namespace monitoring \
    --dry-run=client -o yaml | k apply -f -

echo "===== GRAFANA SECRET ====="

if ! k get secret grafana-admin -n monitoring >/dev/null 2>&1; then

    printf '%s' admin > "$WORK/admin-user"

    openssl rand -hex 24 |
        tr -d '\n' > "$WORK/admin-password"

    k create secret generic grafana-admin \
        -n monitoring \
        --from-file="admin-user=$WORK/admin-user" \
        --from-file="admin-password=$WORK/admin-password"

    rm -f "$WORK/admin-user" "$WORK/admin-password"

fi

echo "===== ADAPTATION K3S ====="

sed 's/hostpath/local-path/g' \
    monitoring/values.yaml > "$WORK/prometheus.yaml"

sed 's/hostpath/local-path/g' \
    monitoring/loki-values.yaml > "$WORK/loki.yaml"

sed 's/\["cheflink-recette"\]/["cheflink-dev", "cheflink-recette", "cheflink-prod"]/' \
    monitoring/alloy-values.yaml > "$WORK/alloy.yaml"

install_chart() {

    local name="$1"
    local repo="$2"
    local chart="$3"
    local version="$4"
    local values="$5"

    {
        cat <<EOF
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: $name
  namespace: kube-system
spec:
  repo: $repo
  chart: $chart
  version: "$version"
  targetNamespace: monitoring
  createNamespace: true
  timeout: 10m
  valuesContent: |-
EOF

        sed 's/^/    /' "$values"

    } | k apply -f -
}

echo "===== INSTALLATION PROMETHEUS GRAFANA ====="

install_chart \
    monitoring \
    https://prometheus-community.github.io/helm-charts \
    kube-prometheus-stack \
    96.11.1 \
    "$WORK/prometheus.yaml"

echo "===== INSTALLATION LOKI ====="

install_chart \
    loki \
    https://grafana-community.github.io/helm-charts \
    loki \
    22.8.1 \
    "$WORK/loki.yaml"

echo "===== INSTALLATION ALLOY ====="

install_chart \
    alloy \
    https://grafana.github.io/helm-charts \
    alloy \
    1.17.0 \
    "$WORK/alloy.yaml"

echo "===== ATTENTE PROMETHEUS OPERATOR ====="

for i in $(seq 1 60); do

    if k get crd prometheusrules.monitoring.coreos.com >/dev/null 2>&1 &&
       k get crd podmonitors.monitoring.coreos.com >/dev/null 2>&1; then
        break
    fi

    sleep 5

done

k wait --for=condition=Established \
    crd/prometheusrules.monitoring.coreos.com \
    crd/podmonitors.monitoring.coreos.com \
    --timeout=180s

echo "===== CONFIGURATION TRAEFIK METRICS ====="

METRICSPORT=$(k get deployment traefik -n kube-system -o json |
    jq -r '[.spec.template.spec.containers[].ports[]? |
        select(.containerPort == 9100) |
        .name][0] // empty')

if [ -n "$METRICSPORT" ]; then

    SELECTOR=$(k get deployment traefik -n kube-system \
        -o json | jq -c '.spec.selector.matchLabels')

    jq -n \
        --argjson selector "$SELECTOR" \
        --arg port "$METRICSPORT" \
        '{
          apiVersion: "monitoring.coreos.com/v1",
          kind: "PodMonitor",
          metadata: {
            name: "cheflink-traefik",
            namespace: "monitoring",
            labels: {release: "monitoring"}
          },
          spec: {
            namespaceSelector: {
              matchNames: ["kube-system"]
            },
            selector: {
              matchLabels: $selector
            },
            podMetricsEndpoints: [{
              port: $port,
              path: "/metrics",
              interval: "15s"
            }]
          }
        }' | k apply -f -

else

    echo "TRAEFIK METRICS PORT REQUIRES VERIFICATION"

fi

echo "===== DASHBOARD GRAFANA ====="

k create configmap cheflink-dashboard \
    -n monitoring \
    --from-file=monitoring/dashboards/cheflink-monitoring.json \
    --dry-run=client -o yaml | k apply -f -

k label configmap cheflink-dashboard \
    -n monitoring grafana_dashboard=1 --overwrite

echo "===== LOKI DATASOURCE ====="

k apply -f monitoring/loki-datasource.yaml

echo "===== ALERTES ====="

k apply -f monitoring/alerts.yaml

echo "===== VERIFICATION MONITORING ====="

k get helmcharts -n kube-system

k get pods,svc,pvc -n monitoring

k get prometheusrules -n monitoring

k get podmonitors -n monitoring

echo "MONITORING CONFIGURATION APPLIED"
