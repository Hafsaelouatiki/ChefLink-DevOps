output "resource_group_name" {
  value = azurerm_resource_group.cheflink.name
}

output "vm_name" {
  value = module.vm.vm_name
}

output "vm_public_ip" {
  value = module.vm.public_ip
}

output "aks_cluster_name" {
  value = try(module.aks[0].cluster_name, null)
}
