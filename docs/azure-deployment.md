# ChefLink - Azure Deployment

## Architecture

- Microsoft Azure virtual machine, France Central
- Terraform modular infrastructure with remote Azure Storage state
- Ansible configuration management
- Kubernetes K3s v1.37.4
- Traefik HTTPS ingress
- Three isolated namespaces: development, recette and production
- Persistent volumes, health probes and HPA
- RBAC and NetworkPolicies
- Vault and External Secrets Operator
- GitHub Actions CI and Security
- Automated recette CD and manual production deployment

## Provisioning

Prerequisites:
- Azure CLI authenticated
- Terraform installed
- Git and PowerShell
- Private backend configuration and Terraform variables
- Validated Docker images published to Docker Hub

Preview infrastructure:

    .\scripts\provision-azure.ps1

Provision infrastructure and applications:

    .\scripts\provision-azure.ps1 -Apply

The script rejects destructive Terraform plans.

For a new cluster, Vault initialization and secure recovery
key storage must be completed separately before configuring
External Secrets and installing the CD service.

## Validated results

- Terraform: No changes
- Ansible second execution: changed=0, failed=0
- Kubernetes: node Ready
- Development: HTTPS 200
- Recette: HTTPS 200
- Production: HTTPS 200
- RBAC: application access to secrets denied
- NetworkPolicies: cross-namespace connection blocked
- External Secrets: SecretSynced in three namespaces
- Rollback: 58 seconds, below the 300-second requirement
- Automatic recette deployment: every 180 seconds

## Continuous deployment

On the Azure VM:

    sudo /usr/local/sbin/cheflink-deploy recette

Manual production deployment:

    sudo /usr/local/sbin/cheflink-deploy prod

Controlled recette rollback test:

    sudo /usr/local/sbin/cheflink-deploy test-rollback

Check the automatic deployment timer:

    sudo systemctl list-timers cheflink-cd.timer

Check deployment logs:

    sudo journalctl -u cheflink-cd.service

## Security

Private keys, Terraform state, saved plans, Vault root tokens
and unseal keys must never be committed to Git.

The NSG restricts SSH and HTTPS to the administrator IP.
Vault recovery material is stored in an encrypted local backup.
Backend TLS secrets are synchronized from Vault.

## Limitations

The three environments share a single Azure VM.
Vault is deployed in standalone mode.
Monitoring was validated in the local Kubernetes environment.
The provisioning script was successfully replayed on the
existing Azure infrastructure; a complete destructive rebuild
was not performed to preserve data.
