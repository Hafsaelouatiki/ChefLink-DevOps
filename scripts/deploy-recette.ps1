param([switch]$Watch)

$ErrorActionPreference = "Stop"

$api = "https://api.github.com/repos/Hafsaelouatiki/ChefLink-DevOps"
$headers = @{ Accept = "application/vnd.github+json" }

function Invoke-Kube {
    param([string[]]$Arguments)

    & kubectl --context docker-desktop -n cheflink-recette @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "Kubernetes command failed."
    }
}

function Deploy-ChefLink {

    $branch = Invoke-RestMethod `
        -Uri "$api/branches/develop" `
        -Headers $headers -TimeoutSec 20

    $sha = $branch.commit.sha

    if ($sha -notmatch '^[a-f0-9]{40}$') {
        throw "Invalid commit SHA."
    }

    $runs = Invoke-RestMethod `
        -Uri "$api/actions/workflows/ci.yml/runs?branch=develop&event=push&status=success&head_sha=$sha&per_page=1" `
        -Headers $headers -TimeoutSec 20

    if ($runs.total_count -eq 0) {
        Write-Host "Waiting for successful CI..."
        return
    }

    $security = Invoke-RestMethod `
        -Uri "$api/actions/workflows/security.yml/runs?branch=develop&event=push&status=success&head_sha=$sha&per_page=1" `
        -Headers $headers -TimeoutSec 20

    if ($security.total_count -eq 0) {
        Write-Host "Waiting for successful Security..."
        return
    }

    $frontend = "hafsa11/cheflink-frontend:$sha"
    $backend = "hafsa11/cheflink-backend:$sha"

    $oldFrontend = Invoke-Kube @(
        "get", "deployment", "frontend",
        "-o=jsonpath={.spec.template.spec.containers[0].image}"
    )

    $oldBackend = Invoke-Kube @(
        "get", "deployment", "backend",
        "-o=jsonpath={.spec.template.spec.containers[0].image}"
    )

    if ($oldFrontend -eq $frontend -and $oldBackend -eq $backend) {
        Write-Host "ChefLink is already up to date."
        return
    }

    Write-Host "Deploying validated version: $sha"

    try {
        Invoke-Kube @(
            "set", "image", "deployment/backend",
            "backend=$backend"
        )

        Invoke-Kube @(
            "rollout", "status", "deployment/backend",
            "--timeout=180s"
        )

        Invoke-Kube @(
            "set", "image", "deployment/frontend",
            "frontend=$frontend"
        )

        Invoke-Kube @(
            "rollout", "status", "deployment/frontend",
            "--timeout=180s"
        )

        $scheme = Invoke-Kube @(
            "get", "deployment", "frontend",
            "-o=jsonpath={.spec.template.spec.containers[0].readinessProbe.httpGet.scheme}"
        )

        if ($scheme -eq "HTTPS") {
            Invoke-Kube @(
                "exec", "deployment/frontend", "--",
                "curl", "--fail", "--silent", "--show-error",
                "--max-time", "15",
                "--cacert", "/etc/cheflink/ca/ca.crt",
                "--output", "/dev/null",
                "https://frontend:8080/api/search"
            )
        } else {
            Invoke-Kube @(
                "exec", "deployment/frontend", "--",
                "curl", "--fail", "--silent", "--show-error",
                "--max-time", "15", "--output", "/dev/null",
                "http://frontend:8080/api/search"
            )
        }

        Write-Host "DEPLOYMENT SUCCESSFUL" -ForegroundColor Green
    }
    catch {
        Write-Host "Deployment failed. Restoring previous images." -ForegroundColor Red

        Invoke-Kube @(
            "set", "image", "deployment/backend",
            "backend=$oldBackend"
        )

        Invoke-Kube @(
            "set", "image", "deployment/frontend",
            "frontend=$oldFrontend"
        )

        Invoke-Kube @(
            "rollout", "status", "deployment/backend",
            "--timeout=180s"
        )

        Invoke-Kube @(
            "rollout", "status", "deployment/frontend",
            "--timeout=180s"
        )

        throw "Deployment stopped after rollback."
    }
}

do {
    Deploy-ChefLink

    if ($Watch) {
        Write-Host "Next verification in 180 seconds..."
        Start-Sleep -Seconds 180
    }
} while ($Watch)


