#!/bin/bash

set -euo pipefail

k() {
    k3s kubectl "$@"
}

START=$(date +%s)

echo "===== SIMULATION DES TROIS ALERTES ====="

k apply -f - <<'YAML'
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: cheflink-cloud-alert-test
  namespace: monitoring
  labels:
    release: monitoring
spec:
  groups:
    - name: cheflink.cloud.test
      interval: 15s
      rules:
        - alert: ChefLinkTestHighCPU
          expr: vector(1)
          for: 30s
          labels:
            severity: warning
            project: cheflink
            test: "true"
          annotations:
            summary: "Simulation CPU Azure"

        - alert: ChefLinkTestHighLatency
          expr: vector(1)
          for: 30s
          labels:
            severity: warning
            project: cheflink
            test: "true"
          annotations:
            summary: "Simulation latence Azure"

        - alert: ChefLinkTestUnavailable
          expr: vector(1)
          for: 30s
          labels:
            severity: critical
            project: cheflink
            test: "true"
          annotations:
            summary: "Simulation indisponibilite Azure"
YAML

k3s kubectl port-forward \
    -n monitoring \
    pod/alertmanager-monitoring-kube-prometheus-alertmanager-0 \
    19093:9093 >/tmp/cheflink-alertmanager.log 2>&1 &

PID=$!

trap 'kill "$PID" 2>/dev/null || true; k3s kubectl delete prometheusrule cheflink-cloud-alert-test -n monitoring --ignore-not-found' EXIT

sleep 5

echo "===== ATTENTE DES ALERTES ====="

COUNT=0

for i in $(seq 1 24); do

    RESULT=$(curl -fsS \
        http://127.0.0.1:19093/api/v2/alerts)

    COUNT=$(echo "$RESULT" | jq \
        '[.[] | select(
            .labels.alertname |
            startswith("ChefLinkTest")
        )] | length')

    echo "Alertes recues : $COUNT/3"

    if [ "$COUNT" -eq 3 ]; then
        break
    fi

    sleep 5

done

if [ "$COUNT" -ne 3 ]; then
    echo "ALERT TEST FAILED"
    exit 1
fi

echo "$RESULT" | jq -r \
    '.[] |
    select(.labels.alertname | startswith("ChefLinkTest")) |
    [.labels.alertname,.labels.severity,.status.state] | @tsv'

END=$(date +%s)

echo "Detection duration: $((END-START)) seconds"

echo "ALL THREE CLOUD TEST ALERTS RECEIVED"
