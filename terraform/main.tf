terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.80"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

provider "azurerm" {
  features {
    virtual_machine {
      # Permite destruir VMs con discos sin advertencia adicional
      delete_os_disk_on_deletion     = true
      graceful_shutdown              = false
      skip_shutdown_and_force_delete = false
    }
  }
}

# ─────────────────────────────────────────────────────────────
# RESOURCE GROUP
# ─────────────────────────────────────────────────────────────
resource "azurerm_resource_group" "main" {
  name     = "mvigueras-RG"
  location = var.location

  tags = local.common_tags
}

# ─────────────────────────────────────────────────────────────
# LOCALS
# ─────────────────────────────────────────────────────────────
locals {
  common_tags = {
    project     = "datadog-ad-lab"
    environment = "lab"
    managed_by  = "terraform"
  }
}
