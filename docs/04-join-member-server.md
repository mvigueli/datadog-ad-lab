# Paso 4: Unir vm-ddagent al dominio

## Pre-requisito: el DC debe estar operacional

Antes de continuar, verificar desde `vm-dc01`:
```powershell
# El DC debe responder en la red
Test-NetConnection -ComputerName 10.0.1.4 -Port 389  # LDAP
# TcpTestSucceeded: True
```

---

## Conectar al Member Server via Azure Bastion

1. Portal Azure → `vm-ddagent` → **Connect** → **Bastion**
2. Credenciales **locales** (aún no está en el dominio):
   - Username: `azureadmin`
   - Password: la de `terraform.tfvars`
3. Click **Connect**

---

## Opción A: Script automatizado

```powershell
.\scripts\member\01-join-domain.ps1 `
    -DomainName "ddlab.local" `
    -DomainAdmin "DDLAB\azureadmin" `
    -DomainPassword "TuPasswordDeTerraform"
```

---

## Opción B: Paso a paso manual

### Paso 4.1 — Verificar configuración de red

Antes de unir al dominio, el member server **debe resolver el dominio AD**.
El Terraform ya configuró el DNS del NIC apuntando a `10.0.1.4` (el DC).

```powershell
# Verificar configuración de red
Get-NetIPConfiguration | Select-Object InterfaceAlias,
    @{N='IPv4';E={$_.IPv4Address.IPAddress}},
    @{N='DNS';E={$_.DNSServer.ServerAddresses}}

# Salida esperada:
# InterfaceAlias  IPv4       DNS
# Ethernet        10.0.1.5   {10.0.1.4, 168.63.129.16}

# Verificar que resuelve el dominio
Resolve-DnsName "ddlab.local" -Server 10.0.1.4

# Salida esperada: debe devolver la IP del DC (10.0.1.4)
```

Si el DNS no apunta al DC, corregirlo:
```powershell
$nic = Get-NetAdapter | Where-Object { $_.Status -eq "Up" }
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex `
    -ServerAddresses "10.0.1.4","168.63.129.16"

# Vaciar caché DNS
Clear-DnsClientCache
```

---

### Paso 4.2 — Verificar conectividad con el DC

```powershell
# Ping al DC
Test-NetConnection -ComputerName 10.0.1.4 -InformationLevel Quiet
# True

# Verificar que el DC responde en los puertos de AD
Test-NetConnection -ComputerName 10.0.1.4 -Port 389   # LDAP
Test-NetConnection -ComputerName 10.0.1.4 -Port 636   # LDAPS
Test-NetConnection -ComputerName 10.0.1.4 -Port 88    # Kerberos
Test-NetConnection -ComputerName 10.0.1.4 -Port 445   # SMB (NETLOGON/SYSVOL)

# Todos deben mostrar: TcpTestSucceeded : True
```

---

### Paso 4.3 — Unir el servidor al dominio

```powershell
# Credenciales del administrador del dominio
$domainCred = Get-Credential "DDLAB\azureadmin"
# Introduce la password cuando se solicite

# Unir al dominio con reinicio automático
Add-Computer `
    -DomainName "ddlab.local" `
    -Credential $domainCred `
    -OUPath "OU=Computers,DC=ddlab,DC=local" `
    -Restart `
    -Force
```

> El servidor se **reiniciará automáticamente**.
> Si no quieres reinicio inmediato, omite `-Restart` y reinicia manualmente
> con `Restart-Computer` cuando estés listo.

---

### Paso 4.4 — Reconectar tras el reinicio

1. Portal Azure → `vm-ddagent` → **Connect** → **Bastion**
2. Ahora puedes usar las credenciales del **dominio**:
   - Username: `DDLAB\azureadmin`
   - Password: la misma de Terraform

---

### Paso 4.5 — Verificar que el servidor está en el dominio

```powershell
# Verificar dominio
(Get-WmiObject Win32_ComputerSystem).Domain
# Resultado: ddlab.local

# Verificar hostname completo
[System.Net.Dns]::GetHostEntry("").HostName
# Resultado: vm-ddagent.ddlab.local

# Ver la unión desde el DC
# (ejecutar esto en vm-dc01)
Get-ADComputer "vm-ddagent" | Select-Object Name, DNSHostName, DistinguishedName
```

---

### Paso 4.6 — Verificar registro DNS

```powershell
# El member server debe haberse registrado en DNS automáticamente
Resolve-DnsName "vm-ddagent.ddlab.local" -Server 10.0.1.4
# Debe devolver 10.0.1.5

# Si no apareció, forzar el registro DNS
ipconfig /registerdns
```

---

## Estado esperado al finalizar

```
vm-ddagent
├── Dominio     : ddlab.local
├── IP privada  : 10.0.1.5
├── DNS primario: 10.0.1.4 (DC)
├── FQDN        : vm-ddagent.ddlab.local
└── Estado      : Listo para configurar permisos y agente
```

---

## Siguiente paso

[05-permisos-member-server.md](05-permisos-member-server.md) — Asignar permisos al usuario `svc-datadog` en este servidor
