#!/bin/bash
set -euo pipefail

umask 077

k() {
    k3s kubectl "$@"
}

BACKUP=/root/cheflink-vault-certs/vault-init.json
CA=/root/cheflink-vault-certs/ca.crt

test -s "$BACKUP"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

git clone --quiet --no-checkout \
    https://github.com/Hafsaelouatiki/ChefLink-DevOps.git \
    "$WORK/repo"

cd "$WORK/repo"

git checkout --quiet "__COMMIT_SHA__"

PODIP=$(k get pod vault-0 -n vault \
    -o jsonpath='{.status.podIP}')

jq -r '"header = \"X-Vault-Token: " + .root_token + "\""' \
    "$BACKUP" > "$WORK/token.conf"

chmod 600 "$WORK/token.conf"

CURL=(
    curl
    --noproxy '*'
    --cacert "$CA"
    --resolve "vault.vault.svc:8200:$PODIP"
    --config "$WORK/token.conf"
    -fsS
    -H "Content-Type: application/json"
)

BASE=https://vault.vault.svc:8200/v1

post() {
    "${CURL[@]}" \
        -X POST \
        --data-binary "@$2" \
        -o /dev/null \
        "$BASE/$1"
}

echo "===== KV VERSION 2 ====="

MOUNTS=$("${CURL[@]}" "$BASE/sys/mounts")

if ! printf '%s' "$MOUNTS" | jq -e \
    '.data["secret/"] // .["secret/"]' >/dev/null; then

    printf '%s' '{"type":"kv","options":{"version":"2"}}' \
        > "$WORK/body.json"

    post sys/mounts/secret "$WORK/body.json"

fi

"${CURL[@]}" "$BASE/sys/mounts" | jq -e \
    '(.data["secret/"] // .["secret/"]).options.version == "2"' \
    >/dev/null

echo "KV V2 READY"

echo "===== AUTHENTIFICATION KUBERNETES ====="

AUTH=$("${CURL[@]}" "$BASE/sys/auth")

if ! printf '%s' "$AUTH" | jq -e \
    '.data["kubernetes/"] // .["kubernetes/"]' >/dev/null; then

    printf '%s' '{"type":"kubernetes"}' > "$WORK/body.json"

    post sys/auth/kubernetes "$WORK/body.json"

fi

VAULT_SA=$(k get pod vault-0 -n vault \
    -o jsonpath='{.spec.serviceAccountName}')

if ! k auth can-i create tokenreviews.authentication.k8s.io \
    --as="system:serviceaccount:vault:$VAULT_SA" \
    >/dev/null; then

    k create clusterrole vault-azure-tokenreview \
        --verb=create \
        --resource=tokenreviews.authentication.k8s.io \
        --dry-run=client -o yaml | k apply -f -

    k create clusterrolebinding vault-azure-tokenreview \
        --clusterrole=vault-azure-tokenreview \
        --serviceaccount="vault:$VAULT_SA" \
        --dry-run=client -o yaml | k apply -f -

fi

k exec -n vault vault-0 -- \
    test -r /var/run/secrets/kubernetes.io/serviceaccount/token

printf '%s' \
    '{"kubernetes_host":"https://kubernetes.default.svc"}' \
    > "$WORK/body.json"

post auth/kubernetes/config "$WORK/body.json"

echo "KUBERNETES AUTH READY"

for ENV in dev recette prod; do

    NS="cheflink-$ENV"

    ROLE="$NS-backend-tls-reader"

    CERTS="/root/cheflink-certificates-$ENV"

    if [ "$ENV" = "recette" ]; then
        CERTS="/root/cheflink-certificates"
    fi

    echo "===== VAULT $ENV ====="

    sed \
        -e "s|cheflink-recette|$NS|g" \
        -e "s|cheflink/recette/|cheflink/$ENV/|g" \
        security/vault-policy.hcl > "$WORK/policy.hcl"

    jq -n --rawfile policy "$WORK/policy.hcl" \
        '{policy:$policy}' > "$WORK/body.json"

    post "sys/policies/acl/$ROLE" "$WORK/body.json"

    sed "s|cheflink-recette|$NS|g" \
        security/vault-role.json > "$WORK/body.json"

    post "auth/kubernetes/role/$ROLE" "$WORK/body.json"

    jq -n \
        --rawfile cert "$CERTS/backend.crt" \
        --rawfile key "$CERTS/backend.key" \
        '{data:{"tls.crt":$cert,"tls.key":$key}}' \
        > "$WORK/secret.json"

    post "secret/data/cheflink/$ENV/backend-tls" \
        "$WORK/secret.json"

    rm -f "$WORK/secret.json"

    k -n "$NS" create configmap cheflink-vault-ca \
        --from-file=ca.crt="$CA" \
        --dry-run=client -o yaml | k apply -f -

    sed "s|cheflink-recette|$NS|g" \
        security/vault-serviceaccount.yaml | k apply -f -

    sed "s|cheflink-recette|$NS|g" \
        security/vault-secretstore.yaml | k apply -f -

    sed \
        -e "s|cheflink-recette|$NS|g" \
        -e "s|cheflink/recette/|cheflink/$ENV/|g" \
        security/vault-externalsecret.yaml | k apply -f -

    k wait --for=condition=Ready \
        secretstore/cheflink-vault-store \
        -n "$NS" --timeout=180s

    k wait --for=condition=Ready \
        externalsecret/cheflink-backend-tls-sync \
        -n "$NS" --timeout=180s

    k get secret cheflink-backend-tls -n "$NS" -o json |
        jq -r '.data["tls.crt"]' |
        base64 -d |
        cmp -s - "$CERTS/backend.crt"

    k get secret cheflink-backend-tls -n "$NS" -o json |
        jq -r '.data["tls.key"]' |
        base64 -d |
        cmp -s - "$CERTS/backend.key"

    echo "$ENV SECRET SYNCHRONIZATION OK"

done

echo "===== VERIFICATION GENERALE ====="

k get secretstores -A

k get externalsecrets -A

k get pods -n vault

k get pods -n external-secrets

rm -f "$BACKUP"

echo "TEMPORARY AZURE INIT BACKUP REMOVED"
echo "ALL VAULT ENVIRONMENTS VALIDATED"