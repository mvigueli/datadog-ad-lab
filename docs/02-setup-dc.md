# Paso 2: Configurar el Domain Controller (vm-dc01)

## Conectar al DC via Azure Bastion

1. Ir al **Portal Azure** → https://portal.azure.com
2. Buscar la VM `vm-dc01` (Resource Group: `rg-ddlab-lab`)
3. Click en **Connect** → **Bastion**
4. Ingresar credenciales:
   - Username: `azureadmin`
   - Password: la que configuraste en `terraform.tfvars`
5. Click **Connect** — se abre una sesión RDP en el browser

> Si Bastion dice "not provisioned yet", esperar 2 minutos más
> y recargar la página.

---

## Abrir PowerShell como Administrador

Una vez en el escritorio de `vm-dc01`:

1. Click derecho en el botón de Inicio (Windows)
2. Seleccionar **Windows PowerShell (Admin)**
3. Confirmar el UAC prompt

---

## Opción A: Ejecutar el script automatizado (recomendado)

Copiar el repositorio o el script al DC y ejecutar:

```powershell
# Ejecutar el script de promoción
.\scripts\dc\01-promote-dc.ps1 -DomainName "ddlab.local" -NetbiosName "DDLAB"
```

El servidor se **reiniciará automáticamente** al finalizar.
Después del reinicio, continuar con el siguiente paso.

---

## Opción B: Instalación manual paso a paso

### Paso 2.1 — Instalar el rol AD Domain Services

```powershell
# Instalar el rol AD DS y herramientas de gestión
Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools

# Verificar instalación
Get-WindowsFeature AD-Domain-Services
```

Salida esperada:
```
Display Name                      Name         Install State
------------                      ----         -------------
[X] Active Directory Domain Svc   AD-Domain-Services  Installed
```

---

### Paso 2.2 — Promover el servidor como Domain Controller

```powershell
# Importar el módulo ADDS
Import-Module ADDSDeployment

# Promover como DC de un NUEVO bosque/dominio
Install-ADDSForest `
    -DomainName "ddlab.local" `
    -DomainNetbiosName "DDLAB" `
    -DomainMode "WinThreshold" `
    -ForestMode "WinThreshold" `
    -InstallDns:$true `
    -SafeModeAdministratorPassword (ConvertTo-SecureString "DsrmPassword!2024" -AsPlainText -Force) `
    -NoRebootOnCompletion:$false `
    -Force:$true
```

> **SafeModeAdministratorPassword** es la password del modo de restauración
> de servicios de directorio (DSRM). Guardala en un lugar seguro.
> Es diferente a la password de administrador del dominio.

El servidor **se reiniciará automáticamente**. Este proceso tarda ~3 minutos.

---

### Paso 2.3 — Reconectar tras el reinicio

1. Volver al Portal Azure → `vm-dc01` → **Connect** → **Bastion**
2. Ahora las credenciales son del **dominio**:
   - Username: `DDLAB\azureadmin`
   - Password: la misma password de `terraform.tfvars`

---

### Paso 2.4 — Verificar que el DC está operacional

```powershell
# Verificar información del dominio
Get-ADDomain

# Salida esperada (extracto):
# DNSRoot                : ddlab.local
# DomainMode             : Windows2016Domain
# Forest                 : ddlab.local
# Name                   : ddlab

# Verificar que el servicio AD está corriendo
Get-Service NTDS, DNS, Netlogon, ADWS | Select-Object Name, Status

# Salida esperada:
# Name     Status
# ----     ------
# NTDS     Running
# DNS      Running
# Netlogon Running
# ADWS     Running

# Verificar que el DC responde como servidor DNS
Resolve-DnsName ddlab.local -Server 127.0.0.1

# Verificar roles FSMO en este DC
netdom query fsmo
```

---

### Paso 2.5 — Verificar DNS

El DC también es el servidor DNS del dominio. Verificar que responde:

```powershell
# El DC debe resolver su propio nombre
nslookup vm-dc01.ddlab.local 127.0.0.1

# Ver las zonas DNS creadas
Get-DnsServerZone | Select-Object ZoneName, ZoneType, IsDsIntegrated

# Salida esperada:
# ZoneName                   ZoneType  IsDsIntegrated
# --------                   --------  --------------
# _msdcs.ddlab.local         Primary   True
# ddlab.local                Primary   True
# ...
```

---

## Troubleshooting del DC

### El servidor no reinicia
```powershell
# Forzar reinicio
Restart-Computer -Force
```

### Error "The operation failed because DNS resolution failed"
```powershell
# Verificar que el adaptador de red tiene DNS apuntando a sí mismo
Get-NetIPConfiguration | Select-Object InterfaceAlias, DNSServer

# Si el DNS primario no es 127.0.0.1, configurarlo:
$nic = Get-NetAdapter | Where-Object { $_.Status -eq "Up" }
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses "127.0.0.1","8.8.8.8"
```

### Error durante Install-ADDSForest
```powershell
# Ver log detallado de la promoción
Get-Content "$env:SystemRoot\debug\dcpromo.log" -Tail 30
```

---

## Estado esperado al finalizar

- `vm-dc01` es el Domain Controller de `ddlab.local`
- El servicio DNS responde en `10.0.1.4`
- El bosque tiene un único DC (adecuado para lab)
- Puedes autenticarte como `DDLAB\azureadmin`

---

## Siguiente paso

[03-create-ad-user.md](03-create-ad-user.md) — Crear el usuario de servicio `svc-datadog` en AD
