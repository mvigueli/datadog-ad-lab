# Paso 1: Desplegar infraestructura en Azure con Terraform

## Pre-requisitos

| Herramienta | Versión mínima | Verificar |
|---|---|---|
| Azure CLI | 2.50+ | `az --version` |
| Terraform | 1.5+ | `terraform --version` |
| Suscripción Azure | activa | `az account show` |

### Instalar Azure CLI (si no está disponible)
```bash
# macOS
brew install azure-cli

# Windows
winget install Microsoft.AzureCLI
```

### Instalar Terraform (si no está disponible)
```bash
# macOS
brew tap hashicorp/tap
brew install hashicorp/tap/terraform

# Windows
winget install Hashicorp.Terraform
```

---

## 1. Autenticarse en Azure

```bash
# Login interactivo (abre el browser)
az login

# Ver suscripciones disponibles
az account list --output table

# Seleccionar la suscripción correcta
az account set --subscription "NOMBRE_O_ID_DE_SUSCRIPCIÓN"

# Verificar suscripción activa
az account show --query "{name:name, id:id, state:state}"
```

---

## 2. Preparar variables de Terraform

```bash
cd datadog-ad-lab/terraform

# Copiar el archivo de variables de ejemplo
cp terraform.tfvars.example terraform.tfvars
```

Editar `terraform.tfvars` con tus valores:

```hcl
# terraform.tfvars
admin_password = "TuPassword!Segura2024"   # CAMBIAR esto
prefix         = "ddlab"
location       = "eastus"
admin_username = "azureadmin"
domain_name    = "ddlab.local"
domain_netbios = "DDLAB"
vm_size        = "Standard_B2s"
```

> La password debe tener: mínimo 12 caracteres, al menos 1 mayúscula,
> 1 minúscula, 1 número y 1 símbolo especial.

---

## 3. Inicializar Terraform

```bash
cd datadog-ad-lab/terraform

terraform init
```

Salida esperada:
```
Initializing the backend...
Initializing provider plugins...
- Finding hashicorp/azurerm versions matching "~> 3.80"...
- Installing hashicorp/azurerm v3.85.0...

Terraform has been successfully initialized!
```

---

## 4. Validar la configuración

```bash
terraform validate
```

Salida esperada:
```
Success! The configuration is valid.
```

---

## 5. Ver el plan de recursos a crear

```bash
terraform plan
```

Revisa la salida. Deberías ver **~12 recursos** a crear:
- 1 Resource Group
- 1 Virtual Network
- 2 Subnets (snet-servers + AzureBastionSubnet)
- 1 NSG + 1 NSG Association
- 1 Public IP (para Bastion)
- 1 Azure Bastion Host
- 2 NICs (dc01 + ddagent)
- 2 VMs (dc01 + ddagent)
- 2 OS Disks (incluidos en las VMs)

---

## 6. Aplicar el plan (desplegar)

```bash
terraform apply
```

Cuando pregunte `Do you want to perform these actions?`, escribir `yes`.

> El despliegue tarda aproximadamente **8-12 minutos** principalmente
> por Azure Bastion que tarda ~5 minutos en aprovisionar.

### Salida al finalizar

```
Apply complete! Resources: 12 added, 0 changed, 0 destroyed.

Outputs:

resource_group_name  = "rg-ddlab-lab"
vm_dc01_name         = "vm-dc01"
vm_dc01_private_ip   = "10.0.1.4"
vm_ddagent_name      = "vm-ddagent"
vm_ddagent_private_ip = "10.0.1.5"
bastion_name         = "bastion-ddlab"
admin_username       = "azureadmin"
domain_name          = "ddlab.local"

next_steps = <<EOT
  Instrucciones para continuar...
EOT
```

---

## 7. Verificar en el Portal Azure

1. Ir a https://portal.azure.com
2. Buscar el Resource Group `rg-ddlab-lab`
3. Verificar que todos los recursos están en estado **"Succeeded"**

---

## Costo estimado del lab

| Recurso | Costo/hora (aprox.) |
|---|---|
| vm-dc01 (Standard_B2s) | ~$0.042/hr |
| vm-ddagent (Standard_B2s) | ~$0.042/hr |
| Azure Bastion (Basic) | ~$0.19/hr |
| Discos Premium SSD (2x 128GB) | ~$0.006/hr |
| **Total aprox.** | **~$0.28/hr** |

> Apagar las VMs cuando no se usen: `az vm deallocate`
> Bastion se cobra aunque las VMs estén detenidas.
> Para eliminar todo: `terraform destroy`

---

## Eliminar el lab al terminar

```bash
# Destruir TODOS los recursos de Azure
terraform destroy

# Confirmar con: yes
```

---

## Siguiente paso

Con la infraestructura lista, continuar con:
[02-setup-dc.md](02-setup-dc.md) — Promover vm-dc01 como Domain Controller
