# ─────────────────────────────────────────────────────────────
# VIRTUAL NETWORK
# ─────────────────────────────────────────────────────────────
resource "azurerm_virtual_network" "main" {
  name                = "vnet-${var.prefix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = [var.vnet_address_space]

  # El DNS de la VNet apunta al DC para que las VMs resuelvan el dominio AD
  # NOTA: Esto se configura DESPUÉS de que el DC esté promocionado.
  # En el paso a paso, se actualiza este valor con:
  #   terraform apply -var="dc_private_ip=10.0.1.4"
  # o directamente en el portal Azure → VNet → DNS servers
  dns_servers = [var.dc_private_ip, "168.63.129.16"]

  tags = local.common_tags
}

# ─────────────────────────────────────────────────────────────
# SUBREDES
# ─────────────────────────────────────────────────────────────

# Subred para las VMs (DC + Member Server)
resource "azurerm_subnet" "servers" {
  name                 = "snet-servers"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [var.subnet_servers]
}

# Subred para Azure Bastion — el nombre DEBE ser "AzureBastionSubnet"
resource "azurerm_subnet" "bastion" {
  name                 = "AzureBastionSubnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [var.subnet_bastion]
}

# ─────────────────────────────────────────────────────────────
# NETWORK SECURITY GROUP (para subred de servers)
# ─────────────────────────────────────────────────────────────
resource "azurerm_network_security_group" "servers" {
  name                = "nsg-${var.prefix}-servers"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  # DENY: RDP directo desde internet (usamos Bastion)
  security_rule {
    name                       = "Deny-RDP-Internet"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3389"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }

  # ALLOW: tráfico interno entre VMs de la misma subred
  security_rule {
    name                       = "Allow-Internal"
    priority                   = 200
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = var.subnet_servers
    destination_address_prefix = var.subnet_servers
  }

  # ALLOW: tráfico HTTPS saliente (Datadog Agent → datadoghq.com)
  security_rule {
    name                       = "Allow-HTTPS-Outbound"
    priority                   = 100
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "Internet"
  }

  tags = local.common_tags
}

# Asociar NSG a la subred de servers
resource "azurerm_subnet_network_security_group_association" "servers" {
  subnet_id                 = azurerm_subnet.servers.id
  network_security_group_id = azurerm_network_security_group.servers.id
}

# ─────────────────────────────────────────────────────────────
# AZURE BASTION
# ─────────────────────────────────────────────────────────────

# Public IP para Bastion (requiere SKU Standard)
resource "azurerm_public_ip" "bastion" {
  name                = "pip-bastion-${var.prefix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = local.common_tags
}

# Azure Bastion Host
resource "azurerm_bastion_host" "main" {
  name                = "bastion-${var.prefix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"

  ip_configuration {
    name                 = "configuration"
    subnet_id            = azurerm_subnet.bastion.id
    public_ip_address_id = azurerm_public_ip.bastion.id
  }

  tags = local.common_tags
}
