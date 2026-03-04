# Datadog Agent Lab — Active Directory + Azure

Lab completo para aprender a instalar y configurar el Datadog Agent
en un servidor Windows unido a Active Directory, usando infraestructura
en Azure creada con Terraform.

---

## Arquitectura

```
Azure East US  ·  Resource Group: rg-ddlab-lab
│
└── VNet: vnet-ddlab (10.0.0.0/16)
    │
    ├── snet-servers (10.0.1.0/24)
    │   ├── vm-dc01     (10.0.1.4)  Domain Controller · ddlab.local
    │   └── vm-ddagent  (10.0.1.5)  Member Server     · Datadog Agent aquí
    │
    └── AzureBastionSubnet (10.0.2.0/27)
        └── Azure Bastion  →  RDP seguro desde el browser
```

> El Datadog Agent se instala en **vm-ddagent** (member server),
> **NO en el Domain Controller**. Ver [docs/00-arquitectura.md](docs/00-arquitectura.md)
> para entender por qué.

---

## Objetivos de aprendizaje

1. Crear infraestructura Windows + AD en Azure con Terraform
2. Promover un Domain Controller y crear un dominio desde cero
3. Entender qué permisos necesita el usuario de servicio de Datadog
4. Unir un servidor Windows al dominio (domain join)
5. Asignar permisos locales manualmente (grupos, WMI, secpol)
6. Instalar y configurar el Datadog Agent paso a paso

---

## Estructura del proyecto

```
datadog-ad-lab/
├── README.md
│
├── terraform/                    # Infraestructura Azure (IaC)
│   ├── main.tf                   Resource Group + Provider
│   ├── variables.tf              Variables de entrada
│   ├── outputs.tf                IPs, nombres y next steps
│   ├── network.tf                VNet, subnets, NSG, Bastion
│   ├── vm-dc01.tf                VM Domain Controller
│   ├── vm-ddagent.tf             VM Member Server
│   └── terraform.tfvars.example  Variables de ejemplo
│
├── docs/                         # Guías paso a paso
│   ├── 00-arquitectura.md        Diagrama y decisiones de diseño
│   ├── 01-deploy-azure.md        Terraform init/plan/apply
│   ├── 02-setup-dc.md            Promover DC y crear dominio
│   ├── 03-create-ad-user.md      Crear cuenta svc-datadog en AD
│   ├── 04-join-member-server.md  Unir vm-ddagent al dominio
│   ├── 05-permisos-member-server.md  Permisos locales (detallado)
│   ├── 06-instalar-agente-manual.md  Instalación del Datadog Agent
│   └── 07-troubleshooting.md     Problemas frecuentes
│
├── scripts/
│   ├── dc/                       Scripts para ejecutar EN el DC
│   │   ├── 01-promote-dc.ps1     Install-ADDSForest
│   │   └── 02-create-ad-user.ps1 Crear svc-datadog en AD
│   └── member/                   Scripts para ejecutar EN vm-ddagent
│       ├── 01-join-domain.ps1    Add-Computer + verificación DNS
│       ├── 02-set-local-permissions.ps1  Grupos + WMI + secedit
│       └── 03-install-agent.ps1  Descarga + MSI silencioso
│
├── config/datadog/               Configuraciones del agente
│   ├── datadog.yaml              Config principal
│   ├── active_directory.yaml     Integración AD (LDAP)
│   ├── win32_event_log.yaml      Windows Event Log
│   └── windows_perf_counters.yaml  Performance Counters
│
└── tests/
    ├── verify-permissions.ps1    Verifica los 4 permisos
    └── verify-agent.ps1          Verifica instalación y conectividad
```

---

## Inicio rápido

### Pre-requisitos
- Azure CLI instalado y autenticado (`az login`)
- Terraform >= 1.5
- API Key de Datadog (https://app.datadoghq.com/organization-settings/api-keys)

### Flujo completo (6 pasos)

```bash
# 1. Desplegar infraestructura en Azure
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Editar terraform.tfvars con tu password
terraform init && terraform apply
```

```powershell
# 2. En vm-dc01 (via Azure Bastion):
.\scripts\dc\01-promote-dc.ps1 -DomainName "ddlab.local"
# El servidor se reinicia automáticamente

# 3. En vm-dc01 (tras el reinicio, como DDLAB\azureadmin):
.\scripts\dc\02-create-ad-user.ps1 -Password "DatadogSvc!2024"
```

```powershell
# 4. En vm-ddagent (via Azure Bastion):
.\scripts\member\01-join-domain.ps1 -DomainAdmin "DDLAB\azureadmin" -DomainPassword "TuPass"
# El servidor se reinicia automáticamente

# 5. En vm-ddagent (tras el reinicio, como DDLAB\azureadmin):
.\scripts\member\02-set-local-permissions.ps1 -Domain "DDLAB"
.\tests\verify-permissions.ps1 -Username "DDLAB\svc-datadog"

# 6. Instalar el Datadog Agent
.\scripts\member\03-install-agent.ps1 -ApiKey "TU_API_KEY" -ServicePassword "DatadogSvc!2024"
```

---

## Permisos que aprenderás a configurar

| Permiso | Tipo | Por qué lo necesita el agente |
|---|---|---|
| `Event Log Readers` | Grupo local del servidor | Leer System/App/Security Event Log |
| `Performance Monitor Users` | Grupo local del servidor | Acceder a contadores WMI/PerfMon |
| `WMI Root\CIMv2` | ACL de namespace WMI | Ejecutar queries WMI del sistema |
| `Log on as a service` | User Right (secpol.msc) | Correr como servicio de Windows |

Guía detallada: [docs/05-permisos-member-server.md](docs/05-permisos-member-server.md)

---

## Costo estimado del lab en Azure

| Recurso | Costo/hora |
|---|---|
| vm-dc01 (Standard_B2s) | ~$0.042 |
| vm-ddagent (Standard_B2s) | ~$0.042 |
| Azure Bastion Basic | ~$0.190 |
| **Total** | **~$0.28/hora** |

Eliminar al terminar: `terraform destroy`

---

## Documentación paso a paso

| Doc | Descripción |
|---|---|
| [00-arquitectura.md](docs/00-arquitectura.md) | Diagrama de la solución y decisiones |
| [01-deploy-azure.md](docs/01-deploy-azure.md) | Desplegar con Terraform |
| [02-setup-dc.md](docs/02-setup-dc.md) | Configurar el Domain Controller |
| [03-create-ad-user.md](docs/03-create-ad-user.md) | Crear usuario svc-datadog |
| [04-join-member-server.md](docs/04-join-member-server.md) | Unir vm-ddagent al dominio |
| [05-permisos-member-server.md](docs/05-permisos-member-server.md) | Permisos locales (detallado) |
| [06-instalar-agente-manual.md](docs/06-instalar-agente-manual.md) | Instalación manual del agente |
| [07-troubleshooting.md](docs/07-troubleshooting.md) | Problemas frecuentes |
