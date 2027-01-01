#!/bin/bash
set -euo pipefail

umask 077

SHA="__COMMIT_SHA__"
NS="cheflink-recette"

k() {
    k3s kubectl "$@"
}

echo "===== CLUSTER ====="
k get nodes

echo "===== SOURCE CODE ====="

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

git clone --quiet --no-checkout \
    https://github.com/Hafsaelouatiki/ChefLink-DevOps.git \
    "$WORK"

cd "$WORK"
git checkout --quiet "$SHA"

echo "===== NAMESPACE ET RBAC ====="

k apply -f k8s/namespace.yaml
k apply -f k8s/rbac.yaml
k apply -f k8s/configmap.yaml
k apply -f k8s/pvc.yaml

echo "===== CERTIFICATS TLS ====="

CERTS="/root/cheflink-certificates"

mkdir -p "$CERTS"
chmod 700 "$CERTS"

if [ ! -f "$CERTS/ca.crt" ]; then
    openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "$CERTS/ca.key" \
        -out "$CERTS/ca.crt" \
        -days 365 -sha256 \
        -subj "/CN=ChefLink Azure CA" \
        -addext "basicConstraints=critical,CA:TRUE" \
        -addext "keyUsage=critical,keyCertSign,cRLSign" \
        2>/dev/null
fi

for HOST in backend frontend cheflink.localhost; do

    if [ ! -f "$CERTS/$HOST.crt" ]; then

        openssl req -new -newkey rsa:2048 -nodes \
            -keyout "$CERTS/$HOST.key" \
            -out "$CERTS/$HOST.csr" \
            -subj "/CN=$HOST" \
            2>/dev/null

        printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n' \
            "$HOST" > "$CERTS/$HOST.ext"

        openssl x509 -req \
            -in "$CERTS/$HOST.csr" \
            -CA "$CERTS/ca.crt" \
            -CAkey "$CERTS/ca.key" \
            -CAcreateserial \
            -out "$CERTS/$HOST.crt" \
            -days 365 -sha256 \
            -extfile "$CERTS/$HOST.ext"
    fi

    openssl verify -CAfile "$CERTS/ca.crt" \
        "$CERTS/$HOST.crt"

done

k -n "$NS" create configmap cheflink-internal-ca \
    --from-file=ca.crt="$CERTS/ca.crt" \
    --dry-run=client -o yaml | k apply -f -

BACKEND_SECRET=$(awk '$1=="secretName:" {print $2;exit}' k8s/backend.yaml)

FRONTEND_SECRET=$(awk '$1=="secretName:" {print $2;exit}' k8s/frontend.yaml)

INGRESS="k8s/ingress.yaml"

if [ -f k8s/ingress-tls.yaml ]; then
    INGRESS="k8s/ingress-tls.yaml"
fi

grep -q 'cheflink.localhost' "$INGRESS"

INGRESS_SECRET=$(awk '$1=="secretName:" {print $2;exit}' "$INGRESS")

test -n "$BACKEND_SECRET"
test -n "$FRONTEND_SECRET"
test -n "$INGRESS_SECRET"

create_tls() {
    k -n "$NS" create secret tls "$1" \
        --cert="$CERTS/$2.crt" \
        --key="$CERTS/$2.key" \
        --dry-run=client -o yaml | k apply -f -
}

create_tls "$BACKEND_SECRET" backend
create_tls "$FRONTEND_SECRET" frontend
create_tls "$INGRESS_SECRET" cheflink.localhost

echo "===== CONFIGURATION HTTPS ====="

k apply -f k8s/nginx-tls.yaml
k apply -f k8s/transport-tls.yaml

echo "===== NETWORK POLICIES ====="

k -n kube-system get pods \
    -l app.kubernetes.io/name=traefik

sed 's/kubernetes.io\/metadata.name: traefik/kubernetes.io\/metadata.name: kube-system/' \
    k8s/networkpolicies.yaml | k apply -f -

echo "===== DEPLOIEMENT BACKEND ====="

sed -E "s|hafsa11/cheflink-backend:[a-zA-Z0-9_.-]+|hafsa11/cheflink-backend:$SHA|g" \
    k8s/backend.yaml | k apply -f -

k -n "$NS" rollout status deployment/backend --timeout=300s

echo "===== DEPLOIEMENT FRONTEND ====="

sed -E "s|hafsa11/cheflink-frontend:[a-zA-Z0-9_.-]+|hafsa11/cheflink-frontend:$SHA|g" \
    k8s/frontend.yaml | k apply -f -

k -n "$NS" rollout status deployment/frontend --timeout=300s

echo "===== INGRESS ET AUTOSCALING ====="

k apply -f "$INGRESS"
k apply -f k8s/hpa.yaml

echo "===== VERIFICATION HTTPS INTERNE ====="

k -n "$NS" exec deployment/frontend -- \
    curl -fsS \
    --cacert /etc/cheflink/ca/ca.crt \
    -o /dev/null \
    -w "Internal HTTPS: %{http_code}\n" \
    https://frontend:8080/api/search

echo "===== VERIFICATION INGRESS ====="

curl --noproxy '*' \
    --cacert "$CERTS/ca.crt" \
    --resolve cheflink.localhost:443:127.0.0.1 \
    --retry 15 --retry-all-errors --retry-delay 5 \
    -fsS -o /dev/null \
    -w "Azure HTTPS: %{http_code}\n" \
    https://cheflink.localhost/api/search

echo "===== RESSOURCES CHEFLINK ====="

k -n "$NS" get pods,deployments,svc,pvc,ingress,hpa

echo "AZURE CHEFLINK DEPLOYMENT SUCCESSFUL"