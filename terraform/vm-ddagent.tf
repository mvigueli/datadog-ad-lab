# ─────────────────────────────────────────────────────────────
# VM: MEMBER SERVER — Datadog Agent (vm-ddagent)
# ─────────────────────────────────────────────────────────────
# Este servidor se unirá al dominio ddlab.local y recibirá
# la instalación del Datadog Agent.
# IP estática: var.member_private_ip (default: 10.0.1.5)
# El DNS apunta al DC para resolver ddlab.local
# ─────────────────────────────────────────────────────────────

# NIC del Member Server con IP estática
resource "azurerm_network_interface" "ddagent" {
  name                = "nic-vm-ddagent"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.servers.id
    private_ip_address_allocation = "Static"
    private_ip_address            = var.member_private_ip
  }

  # DNS: primario = DC01 (para resolver el dominio AD)
  #       secundario = Azure DNS (fallback)
  dns_servers = [var.dc_private_ip, "168.63.129.16"]

  tags = local.common_tags
}

# VM del Member Server
resource "azurerm_windows_virtual_machine" "ddagent" {
  name                = "vm-ddagent"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  size                = var.vm_size
  admin_username      = var.admin_username
  admin_password      = var.admin_password

  network_interface_ids = [azurerm_network_interface.ddagent.id]

  os_disk {
    name                 = "osdisk-vm-ddagent"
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

  provision_vm_agent = true

  identity {
    type = "SystemAssigned"
  }

  tags = merge(local.common_tags, {
    role = "member-server-datadog-agent"
  })
}

# ─────────────────────────────────────────────────────────────
# NOTA: Post-deploy manual steps para vm-ddagent
# ─────────────────────────────────────────────────────────────
# REQUISITO: El DC debe estar promocionado ANTES de estos pasos
#
# 1. Conectar via Azure Bastion (usuario local: azureadmin)
# 2. Verificar DNS: Resolve-DnsName ddlab.local
# 3. Unir al dominio: .\scripts\member\01-join-domain.ps1
# 4. Reiniciar y reconectar (ahora con DDLAB\azureadmin)
# 5. Asignar permisos: .\scripts\member\02-set-local-permissions.ps1
# 6. Instalar agente: .\scripts\member\03-install-agent.ps1 -ApiKey "..."
# ─────────────────────────────────────────────────────────────
