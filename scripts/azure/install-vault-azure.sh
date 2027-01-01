#!/bin/bash
set -euo pipefail

umask 077

k() {
    k3s kubectl "$@"
}

echo "===== PREPARATION VAULT ====="

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

git clone --quiet --no-checkout \
    https://github.com/Hafsaelouatiki/ChefLink-DevOps.git "$WORK"

cd "$WORK"

git checkout --quiet "__COMMIT_SHA__"

k create namespace vault \
    --dry-run=client -o yaml | k apply -f -

k create namespace external-secrets \
    --dry-run=client -o yaml | k apply -f -

echo "===== CERTIFICATS VAULT ====="

CERTS=/root/cheflink-vault-certs

mkdir -p "$CERTS"
chmod 700 "$CERTS"

if [ ! -f "$CERTS/ca.crt" ]; then

    openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "$CERTS/ca.key" \
        -out "$CERTS/ca.crt" \
        -days 365 -sha256 \
        -subj "/CN=ChefLink Vault Azure CA" \
        -addext "basicConstraints=critical,CA:TRUE" \
        -addext "keyUsage=critical,keyCertSign,cRLSign" \
        2>/dev/null

fi

if [ ! -f "$CERTS/vault.crt" ]; then

    openssl req -new -newkey rsa:2048 -nodes \
        -keyout "$CERTS/vault.key" \
        -out "$CERTS/vault.csr" \
        -subj "/CN=vault.vault.svc" \
        2>/dev/null

    printf '%s\n' \
        'subjectAltName=DNS:vault,DNS:vault.vault,DNS:vault.vault.svc,DNS:vault.vault.svc.cluster.local,DNS:localhost,IP:127.0.0.1' \
        'extendedKeyUsage=serverAuth' \
        > "$CERTS/vault.ext"

    openssl x509 -req \
        -in "$CERTS/vault.csr" \
        -CA "$CERTS/ca.crt" \
        -CAkey "$CERTS/ca.key" \
        -CAcreateserial \
        -out "$CERTS/vault.crt" \
        -days 365 -sha256 \
        -extfile "$CERTS/vault.ext"

fi

openssl verify \
    -CAfile "$CERTS/ca.crt" \
    "$CERTS/vault.crt"

k -n vault create secret generic vault-server-tls \
    --from-file=vault.crt="$CERTS/vault.crt" \
    --from-file=vault.key="$CERTS/vault.key" \
    --from-file=vault.ca="$CERTS/ca.crt" \
    --dry-run=client -o yaml | k apply -f -

k -n cheflink-recette create configmap cheflink-vault-ca \
    --from-file=ca.crt="$CERTS/ca.crt" \
    --dry-run=client -o yaml | k apply -f -

echo "===== INSTALLATION VAULT ====="

{
cat <<EOF
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: vault
  namespace: kube-system
spec:
  repo: https://helm.releases.hashicorp.com
  chart: vault
  version: "0.35.0"
  targetNamespace: vault
  timeout: 10m
  failurePolicy: abort
  valuesContent: |-
EOF

sed 's/storageClass: hostpath/storageClass: local-path/' \
    security/vault-values.yaml | sed 's/^/    /'

} | k apply -f -

echo "===== INSTALLATION EXTERNAL SECRETS ====="

cat <<EOF | k apply -f -
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: external-secrets
  namespace: kube-system
spec:
  repo: https://charts.external-secrets.io
  chart: external-secrets
  version: "3.0.0"
  targetNamespace: external-secrets
  timeout: 10m
  failurePolicy: abort
  valuesContent: |-
    installCRDs: true
EOF

echo "===== ATTENTE VAULT ====="

for i in $(seq 1 60); do

    if k -n vault get pod vault-0 >/dev/null 2>&1; then
        break
    fi

    sleep 5

done

k -n vault wait \
    --for=jsonpath='{.status.phase}'=Running \
    pod/vault-0 --timeout=300s

echo "===== ATTENTE EXTERNAL SECRETS ====="

for i in $(seq 1 60); do

    COUNT=$(k get deployments -n external-secrets -o name | wc -l)

    if [ "$COUNT" -ge 3 ]; then
        break
    fi

    sleep 5

done

k wait --for=condition=Available \
    deployment --all \
    -n external-secrets \
    --timeout=300s

echo "===== VERIFICATION ====="

k get pods,pvc -n vault

k get pods -n external-secrets

k exec -n vault vault-0 -- vault status || true

echo "VAULT AZURE INSTALLED"