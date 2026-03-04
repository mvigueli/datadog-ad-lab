variable "prefix" {
  description = "Prefijo para nombrar todos los recursos de Azure"
  type        = string
  default     = "ddlab"
}

variable "location" {
  description = "Región de Azure donde se crearán los recursos"
  type        = string
  default     = "eastus"
}

variable "admin_username" {
  description = "Usuario administrador local para las VMs de Windows"
  type        = string
  default     = "azureadmin"
}

variable "admin_password" {
  description = "Password del administrador local. Mínimo 12 chars, mayúsc + minúsc + número + símbolo"
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.admin_password) >= 12
    error_message = "La password debe tener al menos 12 caracteres."
  }
}

variable "vm_size" {
  description = "Tamaño de las VMs (aplica a DC y member server)"
  type        = string
  default     = "Standard_B2s"
}

variable "windows_sku" {
  description = "SKU de Windows Server para las VMs"
  type        = string
  default     = "2022-datacenter-azure-edition"
}

variable "domain_name" {
  description = "Nombre DNS del dominio de Active Directory"
  type        = string
  default     = "ddlab.local"
}

variable "domain_netbios" {
  description = "Nombre NetBIOS del dominio (máx 15 caracteres)"
  type        = string
  default     = "DDLAB"
}

variable "vnet_address_space" {
  description = "Rango CIDR de la VNet"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_servers" {
  description = "CIDR de la subred para las VMs"
  type        = string
  default     = "10.0.1.0/24"
}

variable "subnet_bastion" {
  description = "CIDR de la subred para Azure Bastion (mínimo /27, nombre fijo: AzureBastionSubnet)"
  type        = string
  default     = "10.0.2.0/27"
}

variable "dc_private_ip" {
  description = "IP privada estática para el Domain Controller"
  type        = string
  default     = "10.0.1.4"
}

variable "member_private_ip" {
  description = "IP privada estática para el member server (donde irá el Datadog Agent)"
  type        = string
  default     = "10.0.1.5"
}
