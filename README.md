# Datadog Agent Lab — Active Directory (Azure · AWS · GCP)

Lab completo para aprender a instalar y configurar el Datadog Agent
en un servidor Windows unido a Active Directory. La infraestructura
se puede desplegar en **Azure**, **AWS** o **GCP** usando Terraform.

---

## Arquitectura (igual en las tres nubes)

```
VNet/VPC  10.0.0.0/16
│
└── Subnet servers  10.0.1.0/24
    ├── vm-dc01     (10.0.1.4)  Domain Controller · ddlab.local
    └── vm-ddagent  (10.0.1.5)  Member Server     · Datadog Agent aquí
```

> El Datadog Agent se instala en **vm-ddagent** (member server),
> **NO en el Domain Controller**. Ver [docs/00-arquitectura.md](docs/00-arquitectura.md).

### Acceso remoto a las VMs (sin exponer RDP a internet)

| Nube  | Método              | Notas                                             |
|-------|---------------------|---------------------------------------------------|
| Azure | Azure Bastion       | Recurso dedicado incluido en el Terraform         |
| AWS   | SSM Fleet Manager   | IAM role con `AmazonSSMManagedInstanceCore`       |
| GCP   | IAP + gcloud tunnel | `gcloud compute start-iap-tunnel` en puerto 3389  |

---

## Objetivos de aprendizaje

1. Desplegar infraestructura Windows + AD con Terraform (Azure / AWS / GCP)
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
├── terraform/
│   ├── azure/                        # Infraestructura Azure
│   │   ├── main.tf                   Provider + Resource Group
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── network.tf                VNet, subnets, NSG, Bastion
│   │   ├── vm-dc01.tf
│   │   ├── vm-ddagent.tf
│   │   └── terraform.tfvars.example
│   │
│   ├── aws/                          # Infraestructura AWS
│   │   ├── main.tf                   Provider
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── network.tf                VPC, subnet, SG, IAM (SSM)
│   │   ├── ec2-dc01.tf
│   │   ├── ec2-ddagent.tf
│   │   └── terraform.tfvars.example
│   │
│   └── gcp/                          # Infraestructura GCP
│       ├── main.tf                   Provider
│       ├── variables.tf
│       ├── outputs.tf
│       ├── network.tf                VPC, subnet, firewall, Cloud NAT
│       ├── vm-dc01.tf
│       ├── vm-ddagent.tf
│       └── terraform.tfvars.example
│
├── docs/                             # Guías paso a paso
│   ├── 00-arquitectura.md            Diagrama y decisiones de diseño
│   ├── 01-deploy-azure.md            Terraform init/plan/apply (Azure)
│   ├── 02-setup-dc.md                Promover DC y crear dominio
│   ├── 03-create-ad-user.md          Crear cuenta svc-datadog en AD
│   ├── 04-join-member-server.md      Unir vm-ddagent al dominio
│   ├── 05-permisos-member-server.md  Permisos locales (detallado)
│   ├── 06-instalar-agente-manual.md  Instalación del Datadog Agent
│   └── 07-troubleshooting.md         Problemas frecuentes
│
├── scripts/
│   ├── dc/                           Scripts para ejecutar EN el DC
│   │   ├── 01-promote-dc.ps1         Install-ADDSForest
│   │   └── 02-create-ad-user.ps1     Crear svc-datadog en AD
│   └── member/                       Scripts para ejecutar EN vm-ddagent
│       ├── 01-join-domain.ps1        Add-Computer + verificación DNS
│       ├── 02-set-local-permissions.ps1  Grupos + WMI + secedit
│       └── 03-install-agent.ps1      Descarga + MSI silencioso
│
├── config/datadog/                   Configuraciones del agente
│   ├── datadog.yaml
│   ├── active_directory.yaml
│   ├── win32_event_log.yaml
│   └── windows_perf_counters.yaml
│
└── tests/
    ├── verify-permissions.ps1        Verifica los 4 permisos
    └── verify-agent.ps1              Verifica instalación y conectividad
```

---

## Inicio rápido

### 1. Elegir nube y desplegar infraestructura

```bash
# Azure
cd terraform/azure
cp terraform.tfvars.example terraform.tfvars
# Editar terraform.tfvars con tu subscription y password
terraform init && terraform apply

# AWS
cd terraform/aws
cp terraform.tfvars.example terraform.tfvars
# Editar terraform.tfvars con tu password (las credenciales AWS van en env vars o ~/.aws/credentials)
terraform init && terraform apply

# GCP
cd terraform/gcp
cp terraform.tfvars.example terraform.tfvars
# Editar terraform.tfvars con tu project_id y password
terraform init && terraform apply
```

### 2–6. Configurar el dominio e instalar el agente

```powershell
# 2. En vm-dc01 — promover a Domain Controller:
.\scripts\dc\01-promote-dc.ps1 -DomainName "ddlab.local"
# El servidor se reinicia automáticamente

# 3. En vm-dc01 (tras reinicio) — crear usuario de servicio:
.\scripts\dc\02-create-ad-user.ps1 -Password "M0n1t0rLab2026!"

# 4. En vm-ddagent — unir al dominio:
.\scripts\member\01-join-domain.ps1 -DomainAdmin "DDLAB\azureadmin" -DomainPassword "TuPass"
# El servidor se reinicia automáticamente

# 5. En vm-ddagent (tras reinicio) — asignar permisos:
.\scripts\member\02-set-local-permissions.ps1 -Domain "DDLAB"
.\tests\verify-permissions.ps1 -Username "DDLAB\svc-datadog"

# 6. Instalar el Datadog Agent:
.\scripts\member\03-install-agent.ps1 -ApiKey "TU_API_KEY" -ServicePassword "M0n1t0rLab2026!"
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

## Costo estimado del lab

### Azure (East US)

| Recurso | Costo/hora |
|---|---|
| vm-dc01 (Standard_B2s) | ~$0.042 |
| vm-ddagent (Standard_B2s) | ~$0.042 |
| Azure Bastion Basic | ~$0.190 |
| **Total** | **~$0.28/hora** |

### AWS (us-east-1)

| Recurso | Costo/hora |
|---|---|
| dc01 (t3.medium) | ~$0.042 |
| ddagent (t3.medium) | ~$0.042 |
| SSM Fleet Manager | gratis |
| **Total** | **~$0.08/hora** |

### GCP (us-east1)

| Recurso | Costo/hora |
|---|---|
| dc01 (e2-medium) | ~$0.034 |
| ddagent (e2-medium) | ~$0.034 |
| Cloud NAT | ~$0.045 |
| **Total** | **~$0.11/hora** |

> Siempre eliminar al terminar: `terraform destroy`

---

## Documentación paso a paso

| Doc | Descripción |
|---|---|
| [00-arquitectura.md](docs/00-arquitectura.md) | Diagrama de la solución y decisiones |
| [01-deploy-azure.md](docs/01-deploy-azure.md) | Desplegar con Terraform (Azure) |
| [02-setup-dc.md](docs/02-setup-dc.md) | Configurar el Domain Controller |
| [03-create-ad-user.md](docs/03-create-ad-user.md) | Crear usuario svc-datadog |
| [04-join-member-server.md](docs/04-join-member-server.md) | Unir vm-ddagent al dominio |
| [05-permisos-member-server.md](docs/05-permisos-member-server.md) | Permisos locales (detallado) |
| [06-instalar-agente-manual.md](docs/06-instalar-agente-manual.md) | Instalación manual del agente |
| [07-troubleshooting.md](docs/07-troubleshooting.md) | Problemas frecuentes |
