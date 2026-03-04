# Paso 5: Permisos en el Member Server (vm-ddagent)

## Contexto: ¿Qué permisos necesita el agente y por qué?

El Datadog Agent corre como el servicio `datadogagent` en Windows.
Para recolectar métricas del sistema necesita **leer** recursos protegidos.
Cada permiso permite acceder a un tipo de dato específico:

```
svc-datadog (cuenta de servicio)
│
├── Event Log Readers        → leer System/App/Security Event Log
│   (grupo local del member server)
│
├── Performance Monitor Users → leer contadores WMI y PerfMon
│   (grupo local del member server)
│
├── WMI Root\CIMv2 (ACL)     → ejecutar queries WMI
│   (permiso de namespace)
│
└── Log on as a service      → ejecutar como servicio de Windows
    (User Right Assignment)
```

**Principio de mínimo privilegio**: El usuario NO necesita ser:
- Administrador local
- Domain Admin
- Ningún grupo de privilegio elevado

---

## Ejecutar todos los pasos como Administrador Local

En `vm-ddagent`, abrir **PowerShell (Admin)**:
click derecho en el menú Inicio → Windows PowerShell (Admin)

---

## Permiso 1: Event Log Readers

### ¿Por qué es necesario?
El Event Log de Windows contiene eventos del sistema, seguridad y aplicaciones.
Sin este permiso, el check `win32_event_log` fallará con **Access Denied**.

### Asignar via PowerShell
```powershell
# Añadir svc-datadog al grupo "Event Log Readers"
Add-LocalGroupMember -Group "Event Log Readers" -Member "DDLAB\svc-datadog"

# Verificar
Get-LocalGroupMember -Group "Event Log Readers" |
    Where-Object { $_.Name -like "*svc-datadog*" }

# Salida esperada:
# ObjectClass Name                PrincipalSource
# ----------- ----                ---------------
# User        DDLAB\svc-datadog  ActiveDirectory
```

### Asignar via GUI (lusrmgr.msc)
```
1. Win+R → lusrmgr.msc → Enter
2. Groups → Event Log Readers → doble click
3. Add... → Object Types: Users → Locations: DDLAB
4. Escribir: svc-datadog → Check Names → OK
5. OK
```

### Verificar acceso al Event Log
```powershell
# Probar que puede leer el Event Log System
$cred = New-Object System.Management.Automation.PSCredential(
    "DDLAB\svc-datadog",
    (ConvertTo-SecureString "DatadogSvc!2024" -AsPlainText -Force)
)

# Esto simula el acceso del agente
Invoke-Command -ComputerName localhost -Credential $cred -ScriptBlock {
    Get-EventLog -LogName System -Newest 1
}
# Debe devolver el último evento sin error
```

---

## Permiso 2: Performance Monitor Users

### ¿Por qué es necesario?
Los contadores de rendimiento (CPU, memoria, disco, red) se acceden via
WMI y PerfMon. Sin este permiso, el check `windows_performance_counters`
falla y el agente reporta métricas de sistema incompletas.

### Asignar via PowerShell
```powershell
# Añadir svc-datadog al grupo "Performance Monitor Users"
Add-LocalGroupMember -Group "Performance Monitor Users" -Member "DDLAB\svc-datadog"

# Verificar
Get-LocalGroupMember -Group "Performance Monitor Users" |
    Where-Object { $_.Name -like "*svc-datadog*" }
```

### Asignar via GUI (lusrmgr.msc)
```
1. Win+R → lusrmgr.msc → Enter
2. Groups → Performance Monitor Users → doble click
3. Add... → Object Types: Users → Locations: DDLAB
4. Escribir: svc-datadog → Check Names → OK
5. OK
```

### Verificar acceso a Performance Counters
```powershell
# Como usuario actual (proxy de lo que hará el agente)
Get-Counter -Counter "\Processor(_Total)\% Processor Time" -MaxSamples 1
# Debe devolver un número entre 0-100 sin error

Get-Counter -Counter "\Memory\Available MBytes" -MaxSamples 1
# Debe devolver megabytes disponibles sin error
```

---

## Permiso 3: WMI Namespace Security (Root\CIMv2)

### ¿Por qué es necesario?
WMI (Windows Management Instrumentation) es la API que usa el agente
para consultar información del hardware, SO y aplicaciones.
Sin este permiso, queries como `SELECT * FROM Win32_OperatingSystem` fallan.

### Asignar via GUI (wmimgmt.msc) — Paso a paso detallado

```
1. Win+R → wmimgmt.msc → Enter
   Se abre "WMI Management Console"

2. Click derecho en "WMI Control (Local)"
   → Properties

3. En la ventana de propiedades:
   → Tab "Security"

4. Expandir el árbol:
   Root
     └── CIMV2   ← click aquí para seleccionarlo

5. Click en el botón "Security" (abajo a la derecha)
   Se abre la ventana de permisos del namespace

6. Click "Add..."
   → Object Types: marcar "Users"
   → Locations: DDLAB (o el nombre del dominio)
   → En el campo de texto: svc-datadog
   → Click "Check Names"
   → Debe mostrar: DDLAB\svc-datadog
   → OK

7. Seleccionar "DDLAB\svc-datadog" en la lista
   En "Permissions for svc-datadog", marcar ALLOW en:
   ✓ Execute Methods
   ✓ Enable Account
   ✓ Remote Enable
   ✓ Read Security
   (No marcar Write, Create, Delete)

8. Click "Advanced" → seleccionar la entrada svc-datadog
   → Edit → en "Applies to" seleccionar:
     "This namespace and subnamespaces"
   → OK → OK → OK → OK
```

### Asignar via PowerShell (alternativo)
```powershell
# Obtener SID del usuario de dominio
$ntAccount = New-Object System.Security.Principal.NTAccount("DDLAB", "svc-datadog")
$sid = $ntAccount.Translate([System.Security.Principal.SecurityIdentifier])

# Acceder a la seguridad del namespace WMI
$wmiSec   = Get-WmiObject -Namespace "root\cimv2" -Class "__SystemSecurity"
$binSD    = @($wmiSec.GetSD())
$helper   = New-Object System.Management.ManagementClass("Win32_SecurityDescriptorHelper")
$sddl     = $helper.BinarySDToSDDL($binSD.SD).SDDL

# Construir ACE: permitir Execute(0x01) + Enable(0x01) + Remote(0x20) + ReadSecurity(0x20000)
$accessMask = 0x00000001 -bor 0x00000001 -bor 0x00020000  # Enable + ReadSecurity
$newACE = "(A;CI;CCWP;;;$($sid.Value))"  # CC=Execute, WP=Enable, CI=Container Inherit

Write-Host "Configurar manualmente via wmimgmt.msc para mayor claridad visual"
Write-Host "o ejecutar el script: .\scripts\member\02-set-local-permissions.ps1"
```

### Verificar acceso WMI
```powershell
# Test básico de WMI
Get-WmiObject -Class Win32_OperatingSystem -ErrorAction Stop |
    Select-Object Caption, Version, TotalVisibleMemorySize
# Debe devolver información del OS sin error

Get-WmiObject -Class Win32_Processor |
    Select-Object Name, NumberOfCores
# Debe devolver información de CPU
```

---

## Permiso 4: Log on as a service

### ¿Por qué es necesario?
El Datadog Agent es un **servicio de Windows**. Para que un servicio
pueda iniciarse con una cuenta específica, esa cuenta necesita el
**User Right** `SeServiceLogonRight` ("Log on as a service").

Sin este permiso, el instalador MSI falla o el servicio no arranca:
`Error 1069: The service did not start due to a logon failure`

### Asignar via GUI (secpol.msc) — Paso a paso

```
1. Win+R → secpol.msc → Enter
   Se abre "Local Security Policy"

2. Navegar:
   Security Settings
     └── Local Policies
           └── User Rights Assignment

3. Buscar en la lista derecha:
   "Log on as a service" → doble click

4. En la ventana de propiedades:
   → Click "Add User or Group..."
   → Object Types: Users
   → Locations: DDLAB
   → Escribir: svc-datadog
   → "Check Names" → debe mostrar DDLAB\svc-datadog
   → OK → OK

5. Verificar que aparece DDLAB\svc-datadog en la lista
```

### Asignar via PowerShell
```powershell
# Exportar política actual
$tempInf = "$env:TEMP\secpol_export.inf"
$tempSdb = "$env:TEMP\secedit.sdb"
secedit /export /cfg $tempInf /quiet

# Leer y modificar
$content = Get-Content $tempInf -Raw -Encoding Unicode

if ($content -match "SeServiceLogonRight\s*=\s*(.+)") {
    $currentValue = $matches[1].Trim()
    # Añadir el usuario si no está ya
    if ($currentValue -notmatch "svc-datadog") {
        $newValue = "$currentValue,*DDLAB\svc-datadog"
        $content = $content -replace "SeServiceLogonRight\s*=\s*.+",
                                     "SeServiceLogonRight = $newValue"
    }
} else {
    # La línea no existe, añadirla
    $content = $content -replace "\[Privilege Rights\]",
        "[Privilege Rights]`nSeServiceLogonRight = *DDLAB\svc-datadog"
}

$content | Set-Content $tempInf -Encoding Unicode

# Aplicar la política
secedit /configure /db $tempSdb /cfg $tempInf /areas USER_RIGHTS /quiet

Remove-Item $tempInf, $tempSdb -ErrorAction SilentlyContinue

Write-Host "[OK] Log on as a service asignado a DDLAB\svc-datadog"
```

### Verificar el permiso
```powershell
# Exportar política y buscar el permiso
$tempFile = "$env:TEMP\secpol_check.inf"
secedit /export /cfg $tempFile /quiet
$content = Get-Content $tempFile -Raw
if ($content -match "SeServiceLogonRight.*svc-datadog") {
    Write-Host "[OK] svc-datadog tiene Log on as a service"
} else {
    Write-Host "[FAIL] svc-datadog NO tiene Log on as a service"
}
Remove-Item $tempFile -ErrorAction SilentlyContinue
```

---

## Resumen: Verificación de todos los permisos

Ejecuta el script de verificación incluido en el proyecto:

```powershell
.\tests\verify-permissions.ps1 -Username "DDLAB\svc-datadog"
```

Salida esperada cuando todo está correcto:
```
======================================================
  Verificación de permisos: DDLAB\svc-datadog
======================================================

1. Cuenta de usuario en Active Directory
  [PASS] Cuenta habilitada en AD
  [PASS] Cuenta no bloqueada
  [PASS] Password vigente
  [PASS] Password configurada para no expirar

2. Membresía en grupos locales
  [PASS] Miembro de 'Event Log Readers'
  [PASS] Miembro de 'Performance Monitor Users'
  [PASS] Miembro de 'Distributed COM Users'

3. User Rights - Log on as a service
  [PASS] Tiene derecho 'Log on as a service'

4. Acceso WMI
  [PASS] WMI Win32_OperatingSystem accesible
  [PASS] WMI Win32_Processor accesible
  [PASS] WMI Performance Data accesible

5. Acceso a Event Log
  [PASS] Event Log 'System' accesible
  [PASS] Event Log 'Application' accesible
  [PASS] Event Log 'Security' accesible

RESUMEN
  PASS    : 12
  FAIL    : 0
  WARN    : 0

  Todos los permisos están correctamente configurados.
```

---

## Siguiente paso

[06-instalar-agente-manual.md](06-instalar-agente-manual.md) — Instalar el Datadog Agent
