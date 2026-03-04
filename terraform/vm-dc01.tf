# ─────────────────────────────────────────────────────────────
# VM: DOMAIN CONTROLLER (vm-dc01)
# ─────────────────────────────────────────────────────────────
# Este servidor se promoverá como Domain Controller de ddlab.local
# IP estática: var.dc_private_ip (default: 10.0.1.4)
# Rol: Active Directory Domain Services (ADDS)
# ─────────────────────────────────────────────────────────────

# NIC del DC con IP estática
resource "azurerm_network_interface" "dc01" {
  name                = "nic-vm-dc01"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.servers.id
    private_ip_address_allocation = "Static"
    private_ip_address            = var.dc_private_ip
  }

  # DNS servers para que el DC resuelva Azure DNS antes de la promoción
  dns_servers = ["168.63.129.16"]

  tags = local.common_tags
}

# VM del Domain Controller
resource "azurerm_windows_virtual_machine" "dc01" {
  name                = "vm-dc01"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  size                = var.vm_size
  admin_username      = var.admin_username
  admin_password      = var.admin_password

  network_interface_ids = [azurerm_network_interface.dc01.id]

  os_disk {
    name                 = "osdisk-vm-dc01"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 128
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = var.windows_sku
    version   = "latest"
  }

  # Habilitar Azure VM Agent (necesario para extensiones y Bastion)
  provision_vm_agent = true

  # Opciones de licencia (usar BYOL si tienes licencia SA)
  # license_type = "Windows_Server"

  # Zona de disponibilidad (comentado para reducir complejidad del lab)
  # zone = "1"

  identity {
    type = "SystemAssigned"
  }

  tags = merge(local.common_tags, {
    role = "domain-controller"
  })
}

# ─────────────────────────────────────────────────────────────
# NOTA: Post-deploy manual steps para vm-dc01
# ─────────────────────────────────────────────────────────────
# 1. Conectar via Azure Bastion
# 2. Ejecutar: .\scripts\dc\01-promote-dc.ps1 -DomainName "ddlab.local"
# 3. El servidor se reiniciará automáticamente
# 4. Reconectar via Bastion (mismas credenciales, ahora como DDLAB\azureadmin)
# 5. Ejecutar: .\scripts\dc\02-create-ad-user.ps1
# ─────────────────────────────────────────────────────────────
