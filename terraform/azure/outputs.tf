output "resource_group_name" {
  description = "Nombre del Resource Group"
  value       = azurerm_resource_group.main.name
}

output "vm_dc01_name" {
  description = "Nombre de la VM del Domain Controller"
  value       = azurerm_windows_virtual_machine.dc01.name
}

output "vm_dc01_private_ip" {
  description = "IP privada del Domain Controller"
  value       = azurerm_network_interface.dc01.ip_configuration[0].private_ip_address
}

output "vm_ddagent_name" {
  description = "Nombre de la VM donde se instalará el Datadog Agent"
  value       = azurerm_windows_virtual_machine.ddagent.name
}

output "vm_ddagent_private_ip" {
  description = "IP privada del member server (Datadog Agent)"
  value       = azurerm_network_interface.ddagent.ip_configuration[0].private_ip_address
}

output "bastion_name" {
  description = "Nombre del Azure Bastion para acceso RDP"
  value       = azurerm_bastion_host.main.name
}

output "admin_username" {
  description = "Usuario administrador de las VMs"
  value       = var.admin_username
}

output "domain_name" {
  description = "Nombre del dominio AD a crear"
  value       = var.domain_name
}

output "next_steps" {
  description = "Instrucciones para continuar"
  value = <<-EOT

  ═══════════════════════════════════════════════════════════
   Infraestructura desplegada. Próximos pasos:
  ═══════════════════════════════════════════════════════════

  1. CONECTAR AL DC via Azure Bastion:
     Portal Azure → VM "${azurerm_windows_virtual_machine.dc01.name}" → Connect → Bastion
     Usuario: ${var.admin_username}
     IP privada DC: ${azurerm_network_interface.dc01.ip_configuration[0].private_ip_address}

  2. EN EL DC, ejecutar el script de promoción:
     PowerShell (Admin): .\scripts\dc\01-promote-dc.ps1 -DomainName "${var.domain_name}"

  3. Después del reinicio del DC, crear el usuario AD:
     PowerShell (Admin): .\scripts\dc\02-create-ad-user.ps1

  4. CONECTAR AL MEMBER SERVER via Azure Bastion:
     Portal Azure → VM "${azurerm_windows_virtual_machine.ddagent.name}" → Connect → Bastion
     IP privada Member: ${azurerm_network_interface.ddagent.ip_configuration[0].private_ip_address}

  5. EN EL MEMBER SERVER, unir al dominio:
     PowerShell (Admin): .\scripts\member\01-join-domain.ps1 -DomainName "${var.domain_name}"

  6. Asignar permisos y instalar Datadog Agent:
     PowerShell (Admin): .\scripts\member\02-set-local-permissions.ps1
     PowerShell (Admin): .\scripts\member\03-install-agent.ps1 -ApiKey "TU_API_KEY"

  Ver documentación completa en: docs/
  ═══════════════════════════════════════════════════════════
  EOT
}
