# Architecture DevOps - ChefLink

~~~mermaid
flowchart TD
    A[Developpeur] --> B[GitHub]
    B --> C[GitHub Actions]
    C --> D[Docker Hub]
    D --> E[CD PowerShell]
    E --> F[Kubernetes Recette]
    F --> G[Frontend React]
    F --> H[Backend Node.js]
    I[Vault] --> J[External Secrets]
    J --> H
    F --> K[Prometheus]
    K --> L[Grafana]
    K --> M[Alertmanager]
    F --> N[Alloy]
    N --> O[Loki]
~~~

## Resultats

- Kubernetes operationnel en recette
- HPA de 2 a 5 replicas
- Trois alertes Prometheus testees
- Rollback en 30,10 secondes
- Vault et External Secrets operationnels

## Limites

Cloud Azure et production restent a valider.
Notifications externes a verifier.
