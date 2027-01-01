param(
    [switch]$Apply
)

$ErrorActionPreference = "Stop"

Set-Location (Split-Path $PSScriptRoot -Parent)

$dir = Join-Path $env:LOCALAPPDATA "ChefLink-DevOps\azure"

$varFile = Join-Path $dir "recovery.tfvars.json"

$backendFile = Join-Path $dir "backend.hcl"

$planFile = Join-Path $dir "provision-azure.tfplan"

if (-not (Test-Path $varFile)) {
    throw "Missing private Terraform variables"
}

if (-not (Test-Path $backendFile)) {
    throw "Missing backend configuration"
}

function Run-Terraform {

    param([string[]]$Arguments)

    & terraform "-chdir=terraform" @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "Terraform failed"
    }
}

function Run-Remote {

    param(
        [string]$Code,
        [string]$Expected
    )

    $path = Join-Path $dir "provision-remote.sh"

    [System.IO.File]::WriteAllText(
        $path,
        ($Code -replace "`r`n", "`n"),
        [System.Text.UTF8Encoding]::new($false)
    )

    $result = az vm run-command invoke `
        -g rg-cheflink-recette `
        -n vm-cheflink-recette `
        --command-id RunShellScript `
        --scripts "@$path" `
        --query "value[0].message" -o tsv

    $result

    if ($LASTEXITCODE -ne 0 -or
        ($result -join "`n") -notmatch [regex]::Escape($Expected)) {

        throw "Remote validation failed: $Expected"
    }
}

Write-Host "===== TERRAFORM INIT =====" -ForegroundColor Cyan

Run-Terraform @(
    "init",
    "-input=false",
    "-backend-config=$backendFile"
)

Write-Host "===== INFRASTRUCTURE PLAN =====" -ForegroundColor Cyan

Run-Terraform @(
    "plan",
    "-input=false",
    "-lock-timeout=60s",
    "-var-file=$varFile",
    "-out=$planFile"
)

$raw = terraform "-chdir=terraform" show -json $planFile

if ($LASTEXITCODE -ne 0) {
    throw "Plan inspection failed"
}

$plan = ($raw -join "`n") | ConvertFrom-Json

foreach ($change in $plan.resource_changes) {

    if ($change.change.actions -contains "delete") {
        throw "Destructive Terraform plan rejected"
    }
}

Remove-Variable raw,plan

if (-not $Apply) {

    Write-Host "SAFE PLAN VALIDATED" -ForegroundColor Green

    Write-Host "Use -Apply to provision the infrastructure."

    return
}

Write-Host "===== CREATE INFRASTRUCTURE ====="

Run-Terraform @(
    "apply",
    "-lock-timeout=60s",
    $planFile
)

Write-Host "===== INSTALL K3S ====="

$k3s = @"
#!/bin/bash
set -e

if ! command -v k3s >/dev/null 2>&1; then
    curl -fsSL https://get.k3s.io -o /tmp/install-k3s.sh
    INSTALL_K3S_VERSION=v1.37.4+k3s1 sh /tmp/install-k3s.sh
fi

systemctl enable --now k3s

for i in `$(seq 1 36); do
    if k3s kubectl get nodes -o name | grep -q '^node/'; then
        break
    fi
    sleep 5
done

k3s kubectl wait --for=condition=Ready nodes --all --timeout=300s

k3s kubectl get nodes

echo K3S_READY
"@

Run-Remote -Code $k3s -Expected "K3S_READY"

Write-Host "===== VERSION VALIDATION ====="

$api = "https://api.github.com/repos/Hafsaelouatiki/ChefLink-DevOps"

$versions = @{}

foreach ($branch in @("main", "develop")) {

    $sha = (Invoke-RestMethod "$api/branches/$branch").commit.sha

    if ($sha -notmatch '^[a-f0-9]{40}$') {
        throw "Invalid commit"
    }

    foreach ($workflow in @("ci.yml", "security.yml")) {

        $result = Invoke-RestMethod "$api/actions/workflows/$workflow/runs?branch=$branch&event=push&head_sha=$sha&status=success"

        if ($result.total_count -eq 0) {
            throw "Unvalidated workflow: $branch / $workflow"
        }
    }

    $versions[$branch] = $sha
}

Write-Host "===== ANSIBLE ====="

$ansible = (Get-Content scripts/azure/ansible-azure.sh -Raw).Replace(
    "__COMMIT_SHA__", $versions["main"]
).Replace(
    "__SHA__", $versions["main"]
)

Run-Remote -Code $ansible -Expected "ANSIBLE_AZURE_VALIDATED"

$original = Get-Content scripts/azure/deploy-cheflink-azure.sh -Raw

foreach ($environment in @("recette", "dev", "prod")) {

    $branch = "develop"

    if ($environment -eq "prod") {
        $branch = "main"
    }

    $code = $original.Replace(
        "__COMMIT_SHA__", $versions[$branch]
    )

    if ($environment -ne "recette") {

        $code = $code.Replace(
            "cheflink-recette", "cheflink-$environment"
        ).Replace(
            "cheflink.localhost", "cheflink-$environment.localhost"
        ).Replace(
            "/root/cheflink-certificates",
            "/root/cheflink-certificates-$environment"
        )

        $adapt = "sed -i -e 's/cheflink-recette/cheflink-$environment/g' -e 's/cheflink\.localhost/cheflink-$environment.localhost/g' k8s/*.yaml"

        $anchor = 'echo "===== NAMESPACE ET RBAC ====="'

        $code = $code.Replace(
            $anchor,
            "$adapt`n$anchor"
        )
    }

    Run-Remote -Code $code `
        -Expected "AZURE CHEFLINK DEPLOYMENT SUCCESSFUL"
}

Write-Host "===== VAULT INSTALLATION ====="

$vault = (Get-Content scripts/azure/install-vault-azure.sh -Raw).Replace(
    "__COMMIT_SHA__", $versions["main"]
).Replace(
    "__SHA__", $versions["main"]
)

Run-Remote -Code $vault -Expected "VAULT AZURE INSTALLED"

Write-Host "===== MONITORING AZURE ====="

$monitoring = (Get-Content scripts/azure/install-monitoring-azure.sh -Raw).Replace(
    "__SHA__", $versions["main"]
)

Run-Remote -Code $monitoring `
    -Expected "MONITORING CONFIGURATION APPLIED"

$dashboard = [Convert]::ToBase64String(
    [System.IO.File]::ReadAllBytes(
        (Join-Path $PWD.Path "monitoring/azure/dashboard.json")
    )
)

$alerts = [Convert]::ToBase64String(
    [System.IO.File]::ReadAllBytes(
        (Join-Path $PWD.Path "monitoring/azure/alerts.yaml")
    )
)

$configureMonitoring = @"
#!/bin/bash
set -euo pipefail

WORK=`$(mktemp -d)

trap 'rm -rf "`$WORK"' EXIT

printf '%s' '$dashboard' |
    base64 -d > "`$WORK/dashboard.json"

printf '%s' '$alerts' |
    base64 -d > "`$WORK/alerts.yaml"

k3s kubectl create configmap cheflink-cloud-dashboard \
    -n monitoring \
    --from-file="`$WORK/dashboard.json" \
    --dry-run=client -o yaml |
    k3s kubectl apply -f -

k3s kubectl label configmap cheflink-cloud-dashboard \
    -n monitoring grafana_dashboard=1 --overwrite

k3s kubectl apply -f "`$WORK/alerts.yaml"

k3s kubectl rollout status deployment/monitoring-grafana \
    -n monitoring --timeout=300s

k3s kubectl rollout status deployment/alloy \
    -n monitoring --timeout=300s

k3s kubectl rollout status statefulset/loki \
    -n monitoring --timeout=300s

if k3s kubectl get secret cheflink-alertmanager-config \
    -n monitoring >/dev/null 2>&1; then

    k3s kubectl patch alertmanager monitoring-kube-prometheus-alertmanager \
        -n monitoring --type=merge \
        -p '{"spec":{"configSecret":"cheflink-alertmanager-config"}}'

else

    echo "Email secret must be configured securely."

fi

k3s kubectl get pods -n monitoring

echo "AZURE MONITORING PROVISIONED"
"@

Run-Remote -Code $configureMonitoring `
    -Expected "AZURE MONITORING PROVISIONED"

Write-Host "===== VALIDATION DES ENVIRONNEMENTS ====="

$validate = Get-Content scripts/azure/validate-environments.sh -Raw

Run-Remote -Code $validate `
    -Expected "AZURE ENVIRONMENTS VALIDATED"

Write-Host "AZURE INFRASTRUCTURE AND APPLICATIONS PROVISIONED" -ForegroundColor Green

Write-Host "Complete Vault secure initialization and CD installation if this is a new cluster."
