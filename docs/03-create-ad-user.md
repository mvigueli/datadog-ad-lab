# Paso 3: Crear el usuario de servicio svc-datadog en AD

## Contexto: ¿Qué es una cuenta de servicio?

Una **cuenta de servicio** es una cuenta de usuario en AD que:
- **No pertenece a ninguna persona** — la usa un servicio/aplicación
- **Password no expira** — para evitar que el servicio falle de noche
- **No puede iniciar sesión interactiva** (opcional pero recomendado)
- **Principio de mínimo privilegio**: solo tiene los permisos que necesita

Para Datadog, esta cuenta es `svc-datadog` y la usará el `datadogagent` service.

---

## Ejecutar en vm-dc01 (como DDLAB\azureadmin)

### Opción A: Script automatizado

```powershell
.\scripts\dc\02-create-ad-user.ps1 -Password "DatadogSvc!2024"
```

### Opción B: Paso a paso manual

---

### Paso 3.1 — Crear la OU para cuentas de servicio

Separar las cuentas de servicio en su propia OU es una buena práctica:
permite aplicar políticas específicas y facilita la búsqueda/auditoría.

```powershell
# Obtener el DN del dominio
$domainDN = (Get-ADDomain).DistinguishedName
# Resultado: DC=ddlab,DC=local

# Crear la OU
New-ADOrganizationalUnit `
    -Name "ServiceAccounts" `
    -Path $domainDN `
    -Description "Cuentas de servicio - NO mover ni eliminar sin aprobación" `
    -ProtectedFromAccidentalDeletion $true

# Verificar
Get-ADOrganizationalUnit -Filter "Name -eq 'ServiceAccounts'" |
    Select-Object Name, DistinguishedName
```

---

### Paso 3.2 — Crear el usuario svc-datadog

```powershell
$ouPath    = "OU=ServiceAccounts,DC=ddlab,DC=local"
$password  = ConvertTo-SecureString "DatadogSvc!2024" -AsPlainText -Force

New-ADUser `
    -SamAccountName      "svc-datadog" `
    -UserPrincipalName   "svc-datadog@ddlab.local" `
    -Name                "svc-datadog" `
    -GivenName           "Datadog" `
    -Surname             "Service" `
    -DisplayName         "Datadog Service Account" `
    -Description         "Cuenta de servicio para Datadog Agent - NO eliminar" `
    -Path                $ouPath `
    -AccountPassword     $password `
    -Enabled             $true `
    -PasswordNeverExpires $true `
    -CannotChangePassword $true
```

---

### Paso 3.3 — Verificar el usuario creado

```powershell
Get-ADUser "svc-datadog" -Properties * |
    Select-Object SamAccountName,
                  UserPrincipalName,
                  Enabled,
                  PasswordNeverExpires,
                  CannotChangePassword,
                  DistinguishedName
```

Salida esperada:
```
SamAccountName    : svc-datadog
UserPrincipalName : svc-datadog@ddlab.local
Enabled           : True
PasswordNeverExpires: True
CannotChangePassword: True
DistinguishedName : CN=svc-datadog,OU=ServiceAccounts,DC=ddlab,DC=local
```

---

### Paso 3.4 — ¿Qué permisos NO se asignan aquí?

Los grupos `Event Log Readers`, `Performance Monitor Users` son grupos
**locales del member server** — NO grupos de dominio.

Deben asignarse en `vm-ddagent` (el servidor donde corre el agente).
Esto se hace en el [Paso 5: permisos-member-server.md](05-permisos-member-server.md).

**Lo que SÍ se puede hacer aquí (opcional):**
Si quieres que el agente consulte métricas LDAP directamente del DC,
el usuario necesita permiso de lectura en el AD. Para este lab,
con `Domain Users` básico es suficiente para las métricas del `active_directory` check.

```powershell
# OPCIONAL: Verificar que svc-datadog puede leer el AD
# (Domain Users ya tiene acceso de lectura básico)
Get-ADUser "svc-datadog" -Properties MemberOf |
    Select-Object -ExpandProperty MemberOf
# Debe incluir: CN=Domain Users,CN=Users,DC=ddlab,DC=local
```

---

## Anotar las credenciales para los siguientes pasos

Guardar esta información — la necesitarás en el Paso 5 y 6:

```
Dominio       : DDLAB
Usuario       : svc-datadog
UPN           : svc-datadog@ddlab.local
DN completo   : CN=svc-datadog,OU=ServiceAccounts,DC=ddlab,DC=local
Password      : DatadogSvc!2024   ← la que pusiste en el paso 3.2
```

---

## Siguiente paso

[04-join-member-server.md](04-join-member-server.md) — Unir `vm-ddagent` al dominio
