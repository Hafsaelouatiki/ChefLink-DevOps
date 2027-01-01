variable "project_name" {
  type    = string
  default = "cheflink"
}

variable "location" {
  type    = string
  default = "westeurope"
}

variable "environment" {
  type    = string
  default = "recette"
}

variable "vnet_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "vm_subnet_cidr" {
  type    = string
  default = "10.20.1.0/24"
}

variable "aks_subnet_cidr" {
  type    = string
  default = "10.20.2.0/24"
}

variable "vm_size" {
  type    = string
  default = "Standard_B2s"
}

variable "aks_vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}

variable "aks_node_count" {
  type    = number
  default = 2
}

variable "admin_username" {
  type    = string
  default = "azureuser"
}

variable "ssh_public_key_path" {
  type = string
}

variable "admin_cidr" {
  type = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && can(regex("/32$", var.admin_cidr))
    error_message = "Indiquer une adresse IPv4 unique avec /32."
  }
}

variable "enable_aks" {
  type    = bool
  default = true
}
