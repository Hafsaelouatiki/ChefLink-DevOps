#!/bin/bash
set -euo pipefail

umask 077

MODE="${1:-install}"

if [ "$MODE" = "install" ]; then

    install -m 0750 "$0" /usr/local/sbin/cheflink-deploy

    cat > /etc/systemd/system/cheflink-cd.service <<EOF
[Unit]
Description=ChefLink Continuous Deployment
After=k3s.service network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/cheflink-deploy recette
EOF

    cat > /etc/systemd/system/cheflink-cd.timer <<EOF
[Unit]
Description=ChefLink automatic deployment every 3 minutes

[Timer]
OnActiveSec=180s
OnUnitActiveSec=180s
Unit=cheflink-cd.service

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload

    echo "===== DEPLOIEMENT RECETTE ====="

    /usr/local/sbin/cheflink-deploy recette

    echo "===== VALIDATION PRODUCTION MANUELLE ====="

    /usr/local/sbin/cheflink-deploy prod

    echo "===== TEST ROLLBACK RECETTE ====="

    /usr/local/sbin/cheflink-deploy test-rollback

    systemctl enable --now cheflink-cd.timer

    systemctl list-timers cheflink-cd.timer --no-pager

    echo "CLOUD CD INSTALLED AND VALIDATED"

    exit 0

fi

case "$MODE" in

    recette|test-rollback)
        NS=cheflink-recette
        BRANCH=develop
        HOST=cheflink.localhost
        CA=/root/cheflink-certificates/ca.crt
        ;;

    prod)
        NS=cheflink-prod
        BRANCH=main
        HOST=cheflink-prod.localhost
        CA=/root/cheflink-certificates-prod/ca.crt
        ;;

    *)
        echo "Usage: cheflink-deploy recette|prod|test-rollback"
        exit 1
        ;;

esac

exec 9>/run/lock/cheflink-cd.lock

if ! flock -n 9; then
    echo "Another deployment is running"
    exit 1
fi

WORK=$(mktemp -d)

trap 'rm -rf "$WORK"' EXIT

echo "===== RBAC DEPLOYER ====="

k3s kubectl create token cheflink-deployer \
    -n "$NS" --duration=15m > "$WORK/token"

k3s kubectl config view --raw --minify -o json |
    jq --rawfile token "$WORK/token" '
    {
      apiVersion:"v1",
      kind:"Config",
      clusters:.clusters,
      contexts:[
        {
          name:"cd",
          context:{
            cluster:.clusters[0].name,
            user:"deployer"
          }
        }
      ],
      "current-context":"cd",
      users:[
        {
          name:"deployer",
          user:{token:($token|rtrimstr("\n"))}
        }
      ]
    }' > "$WORK/kubeconfig"

rm -f "$WORK/token"

k() {
    k3s kubectl --kubeconfig="$WORK/kubeconfig" \
        -n "$NS" "$@"
}

smoke() {
    curl --noproxy '*' \
        --cacert "$CA" \
        --resolve "$HOST:443:127.0.0.1" \
        --retry 5 --retry-all-errors --retry-delay 2 \
        --max-time 10 \
        -fsS -o /dev/null \
        -w "HTTPS: %{http_code}\n" \
        "https://$HOST/api/search"
}

OLD_BACKEND=$(k get deployment backend \
    -o jsonpath='{.spec.template.spec.containers[0].image}')

OLD_FRONTEND=$(k get deployment frontend \
    -o jsonpath='{.spec.template.spec.containers[0].image}')

restore() {

    echo "===== RESTAURATION DES IMAGES ====="

    k set image deployment/backend backend="$OLD_BACKEND" &&
    k set image deployment/frontend frontend="$OLD_FRONTEND" &&
    k rollout status deployment/backend --timeout=90s &&
    k rollout status deployment/frontend --timeout=90s &&
    smoke

}

if [ "$MODE" = "test-rollback" ]; then

    smoke

    START=$(date +%s)

    INVALID="hafsa11/cheflink-backend:rollback-test-$(date +%s)"

    echo "===== SIMULATION ECHEC CONTROLE ====="

    k set image deployment/backend backend="$INVALID"

    if k rollout status deployment/backend --timeout=45s; then

        restore

        echo "Unexpected successful test image"
        exit 1

    fi

    if ! restore; then
        echo "ROLLBACK FAILED"
        exit 1
    fi

    END=$(date +%s)
    DURATION=$((END-START))

    echo "Rollback total duration: ${DURATION}s"

    if [ "$DURATION" -ge 300 ]; then

        echo "ROLLBACK EXCEEDED 5 MINUTES"
        exit 1

    fi

    echo "ROLLBACK VALIDATED"

    exit 0

fi

API=https://api.github.com/repos/Hafsaelouatiki/ChefLink-DevOps

SHA=$(curl -fsS --max-time 20 "$API/branches/$BRANCH" |
    jq -r '.commit.sha')

if ! [[ "$SHA" =~ ^[a-f0-9]{40}$ ]]; then

    echo "Invalid GitHub commit"
    exit 1

fi

BACKEND="hafsa11/cheflink-backend:$SHA"

FRONTEND="hafsa11/cheflink-frontend:$SHA"

echo "Environment: $NS"
echo "Branch: $BRANCH"
echo "Commit: $SHA"

if [ "$MODE" = "recette" ] &&
   [ "$OLD_BACKEND" = "$BACKEND" ] &&
   [ "$OLD_FRONTEND" = "$FRONTEND" ]; then

    echo "Recette already up to date"

    smoke

    exit 0

fi

for WORKFLOW in ci.yml security.yml; do

    RESULT=$(curl -fsS --max-time 20 \
        "$API/actions/workflows/$WORKFLOW/runs?branch=$BRANCH&event=push&head_sha=$SHA&status=success")

    if ! printf '%s' "$RESULT" | jq -e \
        '.total_count > 0' >/dev/null; then

        echo "Waiting for successful $WORKFLOW"

        exit 0

    fi

    echo "$WORKFLOW : SUCCESS"

done

if [ "$OLD_BACKEND" = "$BACKEND" ] &&
   [ "$OLD_FRONTEND" = "$FRONTEND" ]; then

    smoke

    echo "Validated version already deployed"

    exit 0

fi

if k set image deployment/backend backend="$BACKEND" &&
   k rollout status deployment/backend --timeout=90s &&
   k set image deployment/frontend frontend="$FRONTEND" &&
   k rollout status deployment/frontend --timeout=90s &&
   smoke; then

    echo "DEPLOYMENT SUCCESSFUL"

else

    echo "Deployment failed. Starting rollback."

    restore || {
        echo "ROLLBACK FAILED"
        exit 1
    }

    echo "Previous version restored"

    exit 1

fi