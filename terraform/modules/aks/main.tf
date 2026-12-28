terraform {
  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
    }
  }
}

variable "prefix" { type = string }
variable "resource_group" { type = string }
variable "location" { type = string }
variable "subnet_id" { type = string }
variable "vm_size" { type = string }
variable "node_count" { type = number }
variable "authorized_ips" { type = list(string) }

resource "azurerm_user_assigned_identity" "aks" {
  name                = "identity-${var.prefix}"
  resource_group_name = var.resource_group
  location            = var.location
}

resource "azurerm_role_assignment" "network" {
  scope                = var.subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "main" {
  name                = "aks-${var.prefix}"
  location            = var.location
  resource_group_name = var.resource_group
  dns_prefix          = var.prefix
  sku_tier            = "Free"

  role_based_access_control_enabled = true

  default_node_pool {
    name           = "system"
    node_count     = var.node_count
    vm_size        = var.vm_size
    vnet_subnet_id = var.subnet_id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.30.0.0/16"
    dns_service_ip      = "10.30.0.10"
  }

  api_server_access_profile {
    authorized_ip_ranges = var.authorized_ips
  }

  depends_on = [
    azurerm_role_assignment.network
  ]
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.main.name
}
