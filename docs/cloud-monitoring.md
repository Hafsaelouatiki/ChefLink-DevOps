# ChefLink Azure Monitoring

## Architecture

- Prometheus : collecte des metriques
- Grafana : tableaux de bord
- Loki et Alloy : centralisation des logs
- Alertmanager : notifications Gmail
- Supervision des environnements dev, recette et prod

## Validation

- 9 pods monitoring operationnels
- 3 volumes persistants
- Latence moyenne dev : 6.44 ms
- Latence moyenne recette : 7.13 ms
- Latence moyenne prod : 6.28 ms
- Taux HTTP 5xx : 0 % pendant le test
- 3 alertes simulees recues en 102 secondes
- 3 notifications email envoyees
- 0 echec de notification

## Provisionnement

Le script scripts/provision-azure.ps1 -Apply integre
le monitoring Azure et les configurations du dashboard.

Le rejeu sur une infrastructure existante a ete valide.

Une reconstruction complete depuis une infrastructure
vierge reste a demontrer. Vault, les identifiants SMTP
et l'installation du CD necessitent une configuration
securisee sur un nouveau cluster.

La disponibilite a long terme de 99.5 % reste un objectif,
et non une mesure demontree par les tests ponctuels.
