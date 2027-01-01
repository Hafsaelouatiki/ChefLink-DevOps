#!/bin/bash
set -euo pipefail
umask 077

BACKUP=/root/cheflink-vault-certs/vault-init.json

STATUS=$(k3s kubectl exec -n vault vault-0 -- \
    vault status -format=json || true)

INITIALIZED=$(printf '%s' "$STATUS" | jq -r '.initialized')

if [ "$INITIALIZED" = "false" ]; then

    if [ -e "$BACKUP" ] || [ -e "$BACKUP.pending" ]; then
        echo "Existing recovery material detected. Stop."
        exit 1
    fi

    k3s kubectl exec -n vault vault-0 -- \
        vault operator init \
        -key-shares=1 \
        -key-threshold=1 \
        -format=json > "$BACKUP.pending"

    chmod 600 "$BACKUP.pending"

    jq -e '.root_token and .unseal_keys_b64[0]' \
        "$BACKUP.pending" >/dev/null

    mv "$BACKUP.pending" "$BACKUP"

elif [ "$INITIALIZED" != "true" ]; then

    echo "Cannot determine Vault status"
    exit 1

fi

test -s "$BACKUP"

echo "VAULT INITIALIZED - BACKUP READY"