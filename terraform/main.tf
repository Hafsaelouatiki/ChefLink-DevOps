locals {
  prefix = "${var.project_name}-${var.environment}"

  tags = {
    project     = var.project_name
    environment = var.environment
    managed_by  = "Terraform"
  }
}

resource "azurerm_resource_group" "cheflink" {
  name     = "rg-${local.prefix}"
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "./modules/network"

  prefix          = local.prefix
  resource_group  = azurerm_resource_group.cheflink.name
  location        = azurerm_resource_group.cheflink.location
  vnet_cidr       = var.vnet_cidr
  vm_subnet_cidr  = var.vm_subnet_cidr
  aks_subnet_cidr = var.aks_subnet_cidr
  admin_cidr      = var.admin_cidr
}

module "vm" {
  source = "./modules/vm"

  prefix              = local.prefix
  resource_group      = azurerm_resource_group.cheflink.name
  location            = azurerm_resource_group.cheflink.location
  subnet_id           = module.network.vm_subnet_id
  vm_size             = var.vm_size
  admin_username      = var.admin_username
  ssh_public_key_path = var.ssh_public_key_path
}

module "aks" {
  count  = var.enable_aks ? 1 : 0
  source = "./modules/aks"

  prefix         = local.prefix
  resource_group = azurerm_resource_group.cheflink.name
  location       = azurerm_resource_group.cheflink.location
  subnet_id      = module.network.aks_subnet_id
  vm_size        = var.aks_vm_size
  node_count     = var.aks_node_count

  authorized_ips = [
    var.admin_cidr,
    "${module.vm.public_ip}/32"
  ]
}
