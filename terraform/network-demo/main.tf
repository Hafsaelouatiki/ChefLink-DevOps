terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}

  resource_provider_registrations = "none"
  resource_providers_to_register  = ["Microsoft.Network"]
}

resource "azurerm_resource_group" "demo" {
  name     = "rg-cheflink-network-demo"
  location = "francecentral"

  tags = {
    project    = "cheflink"
    managed_by = "Terraform"
  }
}

module "network" {
  source = "../modules/network"

  prefix          = "cheflink-network-demo"
  resource_group  = azurerm_resource_group.demo.name
  location        = azurerm_resource_group.demo.location
  vnet_cidr       = "10.20.0.0/16"
  vm_subnet_cidr  = "10.20.1.0/24"
  aks_subnet_cidr = "10.20.2.0/24"
  admin_cidr      = "192.0.2.1/32"
}

