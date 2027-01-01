#!/bin/bash

set -euo pipefail

k() {
    k3s kubectl "$@"
}

echo "===== ATTENTE MONITORING ====="

for i in $(seq 1 60); do

    if k get deployment monitoring-grafana \
        -n monitoring >/dev/null 2>&1; then
        break
    fi

    sleep 5

done

k rollout status deployment/monitoring-grafana \
    -n monitoring --timeout=300s

k rollout status deployment/alloy \
    -n monitoring --timeout=300s

k rollout status deployment/loki-gateway \
    -n monitoring --timeout=300s

k rollout status statefulset/loki \
    -n monitoring --timeout=300s

echo "===== PODS MONITORING ====="

k get pods -n monitoring

echo "===== STOCKAGE ====="

k get pvc -n monitoring

echo "===== PROMETHEUS ====="

k get prometheus -n monitoring

echo "===== ALERTMANAGER ====="

k get alertmanager -n monitoring

PROM_POD=$(k get pods -n monitoring -o json |
    jq -r '[.items[] |
        select(.metadata.name | startswith("prometheus-monitoring-")) |
        select(.status.phase == "Running") |
        .metadata.name][0] // empty')

test -n "$PROM_POD"

k wait --for=condition=Ready \
    "pod/$PROM_POD" -n monitoring --timeout=180s

k3s kubectl port-forward \
    -n monitoring "pod/$PROM_POD" \
    19090:9090 >/tmp/cheflink-prometheus.log 2>&1 &

P1=$!

k3s kubectl port-forward \
    -n monitoring svc/loki-gateway \
    13100:80 >/tmp/cheflink-loki.log 2>&1 &

P2=$!

trap 'kill "$P1" "$P2" 2>/dev/null || true' EXIT

sleep 5

echo "===== GENERATION DU TRAFIC HTTPS ====="

for ENV in dev recette prod; do

    case "$ENV" in
        dev)
            HOST=cheflink-dev.localhost
            CERTDIR=/root/cheflink-certificates-dev
            ;;
        recette)
            HOST=cheflink.localhost
            CERTDIR=/root/cheflink-certificates
            ;;
        prod)
            HOST=cheflink-prod.localhost
            CERTDIR=/root/cheflink-certificates-prod
            ;;
    esac

    for i in $(seq 1 5); do

        curl --noproxy '*' \
            --cacert "$CERTDIR/ca.crt" \
            --resolve "$HOST:443:127.0.0.1" \
            -fsS -o /dev/null \
            "https://$HOST/api/search"

    done

    echo "$ENV HTTPS OK"

done

sleep 35

query() {

    curl -fsSG \
        http://127.0.0.1:19090/api/v1/query \
        --data-urlencode "query=$1" |
        jq -c '.data.result[] | {metric,value}'

}

echo "===== CPU ====="

query 'sum by(namespace) (rate(container_cpu_usage_seconds_total{namespace=~"cheflink-.*",container!=""}[2m]))'

echo "===== MEMOIRE ====="

query 'sum by(namespace) (container_memory_working_set_bytes{namespace=~"cheflink-.*",container!=""}) / 1024 / 1024'

echo "===== REQUETES TRAEFIK ====="

query 'sum by(service,code) (traefik_service_requests_total{service=~"cheflink-.*"})'

echo "===== LATENCE ====="

query 'sum by(service) (rate(traefik_service_request_duration_seconds_sum{service=~"cheflink-.*"}[2m])) / sum by(service) (rate(traefik_service_request_duration_seconds_count{service=~"cheflink-.*"}[2m])) * 1000'

echo "===== LOGS LOKI ====="

curl -fsSG \
    http://127.0.0.1:13100/loki/api/v1/query \
    --data-urlencode 'query=sum by(namespace) (count_over_time({namespace=~"cheflink-.*"}[10m]))' |
    jq -c '.data.result[] | {metric,value}'

echo "===== ALERTES PROMETHEUS ====="

curl -fsS \
    http://127.0.0.1:19090/api/v1/rules |
    jq -r '.data.groups[].rules[] |
        select(.name | startswith("ChefLink")) |
        [.name,.health,.state] | @tsv'

echo "MONITORING CHECK COMPLETED"
