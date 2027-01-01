#!/bin/bash
set -euo pipefail

echo "===== INSTALLATION ANSIBLE ====="

if ! command -v ansible-playbook >/dev/null 2>&1; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y ansible-core >/tmp/cheflink-ansible-install.log 2>&1
fi

ansible --version | head -2

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

git clone --quiet --no-checkout \
    https://github.com/Hafsaelouatiki/ChefLink-DevOps.git \
    "$WORK"

cd "$WORK"

git checkout --quiet "__COMMIT_SHA__"

echo "===== PREMIERE EXECUTION ====="

ansible-playbook -i localhost, \
    -c local \
    ansible/playbooks/configure.yml

echo "===== DEUXIEME EXECUTION ====="

ansible-playbook -i localhost, \
    -c local \
    ansible/playbooks/configure.yml

echo "===== VERIFICATION ====="

cat /opt/cheflink/environment.txt

echo "===== PORT HTTPS ====="

ss -lnt | grep ':443' || true

echo "ANSIBLE_AZURE_VALIDATED"