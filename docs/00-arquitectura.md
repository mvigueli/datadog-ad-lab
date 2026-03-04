# Arquitectura del Lab

## Diagrama completo

```
┌─────────────────────────────────────────────────────────────────────┐
│  Azure  ·  Resource Group: rg-ddlab-lab  ·  Region: East US         │
│                                                                      │
│  ┌──────────────────── VNet: vnet-ddlab (10.0.0.0/16) ────────────┐ │
│  │                                                                  │ │
│  │  snet-servers (10.0.1.0/24)                                     │ │
│  │  ┌────────────────────┐    ┌─────────────────────────────────┐  │ │
│  │  │  vm-dc01           │    │  vm-ddagent                     │  │ │
│  │  │  10.0.1.4 (static) │    │  10.0.1.5 (static)             │  │ │
│  │  │                    │    │                                 │  │ │
│  │  │  Windows Server    │    │  Windows Server 2022            │  │ │
│  │  │  2022 Datacenter   │    │  Datacenter                     │  │ │
│  │  │                    │    │                                 │  │ │
│  │  │  Roles:            │◄───│  Unido a: ddlab.local           │  │ │
│  │  │  • AD DS           │LDAP│                                 │  │ │
│  │  │  • DNS             │    │  Datadog Agent 7.x              │  │ │
│  │  │                    │    │  ├── datadogagent (service)     │  │ │
│  │  │  Dominio:          │    │  ├── Active Directory check     │  │ │
│  │  │  ddlab.local       │    │  ├── Win32 Event Log            │  │ │
│  │  └────────────────────┘    │  └── Perf Counters              │  │ │
│  │                            └────────────┬────────────────────┘  │ │
│  │  AzureBastionSubnet (10.0.2.0/27)       │                       │ │
│  │  ┌──────────────────────┐               │ HTTPS 443             │ │
│  │  │  Azure Bastion       │               │                       │ │
│  │  │  (acceso RDP seguro) │               ▼                       │ │
│  │  └────────┬─────────────┘    ┌──────────────────┐              │ │
│  │           │                  │  Datadog Cloud   │              │ │
│  └───────────┼──────────────────│  datadoghq.com   │──────────────┘ │
│              │                  └──────────────────┘                │
└──────────────┼──────────────────────────────────────────────────────┘
               │ HTTPS (browser)
               │
          ┌────▼────┐
          │   Tú    │
          │(browser)│
          └─────────┘
```

---

## Componentes

| Recurso | Nombre | IP | Propósito |
|---------|--------|----|-----------|
| Resource Group | rg-ddlab-lab | — | Contenedor de todos los recursos |
| VNet | vnet-ddlab | 10.0.0.0/16 | Red privada del lab |
| Subred servers | snet-servers | 10.0.1.0/24 | VMs del lab |
| Subred Bastion | AzureBastionSubnet | 10.0.2.0/27 | Acceso RDP seguro |
| NSG | nsg-ddlab-servers | — | Bloquea RDP público, permite tráfico interno |
| Azure Bastion | bastion-ddlab | (IP pública) | RDP desde browser, sin exponer puertos |
| VM Domain Controller | vm-dc01 | 10.0.1.4 | AD DS + DNS para ddlab.local |
| VM Member Server | vm-ddagent | 10.0.1.5 | Unido al dominio, Datadog Agent aquí |

---

## Por qué el agente va en el Member Server, no en el DC

El Domain Controller es un servidor crítico. Instalar software de terceros
directamente en él es una mala práctica por:

1. **Superficie de ataque**: el agente abre conexiones de red salientes
2. **Recursos**: el DC debe dedicar CPU/RAM exclusivamente a AD/DNS
3. **Separación de responsabilidades**: el DC gestiona identidad, el member
   server gestiona cargas de trabajo de aplicación
4. **Recuperabilidad**: si el agente falla, no afecta la autenticación del dominio

El member server `vm-ddagent` está **unido al dominio** (`domain-joined`),
lo que permite al agente:
- Autenticarse con la cuenta de servicio `svc-datadog` del dominio
- Consultar métricas LDAP al DC via red interna
- Leer Performance Counters y Event Log del propio member server

---

## Flujo de datos del Datadog Agent

```
vm-ddagent (10.0.1.5)
  │
  ├── LDAP → vm-dc01:389  (métricas de Active Directory)
  │          replication stats, LDAP binds, Kerberos auth
  │
  ├── WMI local          (métricas del SO del member server)
  │   cpu, memory, disk, network
  │
  ├── Windows Event Log  (logs del member server)
  │   System, Application, Security
  │
  └── HTTPS 443 → datadoghq.com  (envío de métricas y logs)
```

---

## Flujo de implementación

```
Paso 1: terraform apply          → Azure infrastructure
Paso 2: vm-dc01 script           → Promote to Domain Controller
Paso 3: vm-dc01 script           → Create svc-datadog in AD
Paso 4: vm-ddagent script        → Join domain (ddlab.local)
Paso 5: vm-ddagent manual        → Assign local permissions
Paso 6: vm-ddagent manual        → Install Datadog Agent
Paso 7: Verify                   → Agent reports to Datadog UI
```

Documentación paso a paso:
- [01-deploy-azure.md](01-deploy-azure.md)
- [02-setup-dc.md](02-setup-dc.md)
- [03-create-ad-user.md](03-create-ad-user.md)
- [04-join-member-server.md](04-join-member-server.md)
- [05-permisos-member-server.md](05-permisos-member-server.md)
- [06-instalar-agente-manual.md](06-instalar-agente-manual.md)
