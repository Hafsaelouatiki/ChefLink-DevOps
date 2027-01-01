#!/bin/bash
set -e

k() {
    k3s kubectl "$@"
}

for ENV in dev recette prod; do

    NS="cheflink-$ENV"

    HOST="cheflink-$ENV.localhost"
    CERTS="/root/cheflink-certificates-$ENV"

    if [ "$ENV" = "recette" ]; then
        HOST="cheflink.localhost"
        CERTS="/root/cheflink-certificates"
    fi

    echo "===== $ENV ====="

    curl --noproxy '*' \
        --cacert "$CERTS/ca.crt" \
        --resolve "$HOST:443:127.0.0.1" \
        -fsS -o /dev/null \
        -w "HTTPS: %{http_code}\n" \
        "https://$HOST/api/search"

    k get deployments,hpa -n "$NS"

    echo "Application access to secrets:"
    k auth can-i get secrets \
        --as="system:serviceaccount:$NS:cheflink-app" \
        -n "$NS" || true

    echo "Deployer access to backend:"
    k auth can-i patch deployment/backend \
        --as="system:serviceaccount:$NS:cheflink-deployer" \
        -n "$NS"

done

echo "===== ISOLATION DEV -> PROD ====="

IP=$(k get svc backend -n cheflink-prod \
    -o jsonpath='{.spec.clusterIP}')

k exec deployment/backend -n cheflink-dev -- node -e '
const net = require("net");
const s = net.connect(5000, process.argv[1]);
s.setTimeout(5000);
s.on("connect", () => {
    console.log("FAIL: Cross-namespace connection allowed");
    s.destroy();
    process.exitCode = 1;
});
s.on("timeout", () => {
    console.log("PASS: Cross-namespace connection blocked");
    s.destroy();
});
s.on("error", e => {
    console.log(e.code);
    if (e.code === "ECONNREFUSED" || e.code === "ETIMEDOUT")
        console.log("PASS: Cross-namespace connection blocked");
    else
        process.exitCode = 1;
});
' "$IP"

echo "===== NETWORK POLICIES ====="

k get networkpolicies -A

echo "AZURE ENVIRONMENTS VALIDATED"