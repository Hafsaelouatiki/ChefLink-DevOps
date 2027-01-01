#!/bin/bash
set -euo pipefail

BACKUP=/root/cheflink-vault-certs/vault-init.json

CA=/root/cheflink-vault-certs/ca.crt

PODIP=$(k3s kubectl get pod vault-0 -n vault \
    -o jsonpath='{.status.podIP}')

jq -c '{key:.unseal_keys_b64[0]}' "$BACKUP" | \
    curl --noproxy '*' \
        --cacert "$CA" \
        --resolve "vault.vault.svc:8200:$PODIP" \
        -fsS \
        -H "Content-Type: application/json" \
        --data-binary @- \
        https://vault.vault.svc:8200/v1/sys/unseal \
        | jq '{initialized,sealed}'

k3s kubectl wait \
    --for=condition=Ready \
    pod/vault-0 -n vault --timeout=120s

k3s kubectl exec -n vault vault-0 -- vault status

echo "VAULT AZURE UNSEALED"