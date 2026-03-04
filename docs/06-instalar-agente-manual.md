# Paso 6: Instalación manual del Datadog Agent

## Pre-requisitos verificados

Antes de instalar, confirmar:
- [ ] `vm-ddagent` está unido al dominio `ddlab.local`
- [ ] `svc-datadog` tiene todos los permisos del Paso 5
- [ ] Tienes una API Key de Datadog
- [ ] `vm-ddagent` tiene salida HTTPS (puerto 443) a internet

### Obtener la API Key
1. Ir a https://app.datadoghq.com/organization-settings/api-keys
2. Click **New Key** → Nombre: `ddlab-agent`
3. Copiar la API Key (formato: 32 caracteres hexadecimales)

---

## Parte 1: Descargar el instalador

Abrir **PowerShell (Admin)** en `vm-ddagent`:

```powershell
# Crear directorio de trabajo
New-Item -ItemType Directory -Path "C:\DDInstall" -Force

# Descargar el instalador MSI más reciente del Datadog Agent 7
$url  = "https://s3.amazonaws.com/ddagent-windows-stable/datadog-agent-7-latest.amd64.msi"
$dest = "C:\DDInstall\datadog-agent.msi"

Write-Host "Descargando Datadog Agent..." -ForegroundColor Cyan
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing

# Verificar que se descargó correctamente
$file = Get-Item $dest
Write-Host "Descargado: $($file.Name) - $([math]::Round($file.Length/1MB, 1)) MB"
```

---

## Parte 2: Instalación silenciosa con cuenta de servicio AD

Este es el comando de instalación completo. La clave está en los parámetros
`DDAGENTUSER_NAME` y `DDAGENTUSER_PASSWORD` que le dicen al instalador
que use la cuenta de dominio en vez de crear una cuenta local nueva.

```powershell
# Variables de instalación — EDITAR ANTES DE EJECUTAR
$apiKey          = "TU_API_KEY_AQUI"      # 32 caracteres hex
$site            = "datadoghq.com"         # datadoghq.eu para Europa
$serviceAccount  = "DDLAB\svc-datadog"
$servicePassword = "DatadogSvc!2024"       # la del paso 3
$hostname        = "vm-ddagent.ddlab.local"

# Instalar el agente
$logFile = "C:\DDInstall\install.log"

$process = Start-Process -FilePath "msiexec.exe" -ArgumentList @(
    "/i", "C:\DDInstall\datadog-agent.msi",
    "/quiet", "/qn",
    "APIKEY=`"$apiKey`"",
    "SITE=`"$site`"",
    "HOSTNAME=`"$hostname`"",
    "DDAGENTUSER_NAME=`"$serviceAccount`"",
    "DDAGENTUSER_PASSWORD=`"$servicePassword`"",
    "/l*v", "`"$logFile`""
) -Wait -PassThru

if ($process.ExitCode -eq 0) {
    Write-Host "[OK] Instalación exitosa" -ForegroundColor Green
} elseif ($process.ExitCode -eq 3010) {
    Write-Host "[OK] Instalación exitosa - requiere reinicio" -ForegroundColor Yellow
} else {
    Write-Host "[ERROR] Código: $($process.ExitCode)" -ForegroundColor Red
    Write-Host "Ver log: $logFile"
}
```

### ¿Qué hace el instalador con `DDAGENTUSER_NAME`?

El instalador MSI de Datadog:
1. Verifica que la cuenta `DDLAB\svc-datadog` existe en el dominio
2. Asigna el derecho **"Log on as a service"** (si no lo tiene ya)
3. Configura el servicio `datadogagent` para iniciar con esa cuenta
4. Crea los archivos de configuración en `C:\ProgramData\Datadog\`
5. Inicia el servicio automáticamente

---

## Parte 3: Verificar que el servicio inició correctamente

```powershell
# Ver estado del servicio
Get-Service -Name "datadogagent" | Select-Object Status, StartType, Name

# Verificar que usa la cuenta de dominio
Get-WmiObject Win32_Service -Filter "Name='datadogagent'" |
    Select-Object Name, StartName, State

# Salida esperada:
# Name         StartName           State
# ----         ---------           -----
# datadogagent DDLAB\svc-datadog   Running
```

---

## Parte 4: Configurar el agente

### 4.1 Editar la configuración principal

El archivo de configuración está en:
`C:\ProgramData\Datadog\datadog.yaml`

```powershell
# Abrir el archivo en Notepad
notepad "C:\ProgramData\Datadog\datadog.yaml"
```

Las líneas más importantes a verificar/editar:

```yaml
# API Key (debe estar ya configurada por el instalador)
api_key: TU_API_KEY

# Site (debe coincidir con donde tienes la cuenta)
site: datadoghq.com

# Hostname explícito (recomendado para labs)
hostname: vm-ddagent.ddlab.local

# Tags del host
tags:
  - env:lab
  - role:member-server
  - domain:ddlab.local

# Logs habilitados
logs_enabled: true
```

Guardar el archivo (Ctrl+S) y cerrar Notepad.

---

### 4.2 Configurar integración Active Directory

Esta integración permite al agente consultar métricas LDAP del DC.

```powershell
# Crear el directorio de la integración
$adDir = "C:\ProgramData\Datadog\conf.d\active_directory.d"
New-Item -ItemType Directory -Path $adDir -Force

# Copiar la configuración del repositorio
Copy-Item ".\config\datadog\active_directory.yaml" "$adDir\conf.yaml"

# EDITAR: reemplazar los placeholders con valores reales
notepad "$adDir\conf.yaml"
```

En el archivo, editar:
```yaml
instances:
  - host: 10.0.1.4          # IP del DC
    port: 389
    bind_dn: "CN=svc-datadog,OU=ServiceAccounts,DC=ddlab,DC=local"
    bind_password: "DatadogSvc!2024"
    base_dn: "DC=ddlab,DC=local"
```

---

### 4.3 Configurar Windows Event Log

```powershell
$evtDir = "C:\ProgramData\Datadog\conf.d\win32_event_log.d"
New-Item -ItemType Directory -Path $evtDir -Force
Copy-Item ".\config\datadog\win32_event_log.yaml" "$evtDir\conf.yaml"

# La configuración predeterminada ya está bien configurada
# para el lab. Ver el archivo si quieres ajustar qué eventos recolectar.
```

---

### 4.4 Configurar Performance Counters

```powershell
$perfDir = "C:\ProgramData\Datadog\conf.d\windows_performance_counters.d"
New-Item -ItemType Directory -Path $perfDir -Force
Copy-Item ".\config\datadog\windows_perf_counters.yaml" "$perfDir\conf.yaml"
```

---

## Parte 5: Reiniciar el agente

```powershell
# Reiniciar para aplicar toda la configuración
Restart-Service -Name "datadogagent" -Force

# Esperar 5 segundos y verificar estado
Start-Sleep -Seconds 5
Get-Service -Name "datadogagent"
# Status: Running
```

---

## Parte 6: Verificar con el CLI del agente

El Datadog Agent tiene su propia CLI que permite verificar el estado:

```powershell
# Acceso rápido al CLI del agente
$agent = "C:\Program Files\Datadog\Datadog Agent\bin\agent\agent.exe"

# Ver estado completo del agente
& $agent status

# Ejecutar diagnóstico de conectividad
& $agent diagnose

# Ejecutar check específico de Active Directory
& $agent check active_directory

# Ver logs en tiempo real
Get-Content "C:\ProgramData\Datadog\logs\agent.log" -Tail 50 -Wait
```

Salida esperada de `agent status` (extracto):
```
Agent (v7.xx.x)
  Status: Running
  Uptime: ...

  ============
  Collector
  ============

  Running Checks
  ==============

    active_directory (3.0.0)
    -------------------------
      Instance ID: active_directory:xxxx [OK]
      Total Runs: 1
      Metric Samples: 12, Total: 12

    win32_event_log (2.0.0)
    ------------------------
      Instance ID: win32_event_log:xxxx [OK]

    windows_performance_counters (4.0.0)
    -------------------------------------
      Instance ID: windows_performance_counters:xxxx [OK]
```

---

## Parte 7: Verificar en la UI de Datadog

1. Ir a https://app.datadoghq.com/infrastructure
2. Buscar `vm-ddagent` o el hostname configurado
3. El host debe aparecer en **verde** en menos de 2 minutos

### Ver métricas del host
- Infrastructure → `vm-ddagent` → **Host Map**
- Metrics → Explorer → buscar `windows.cpu.usage{host:vm-ddagent.ddlab.local}`

### Ver logs del Event Log
- Logs → buscar `source:windows.events host:vm-ddagent.ddlab.local`

---

## Resumen de archivos de configuración

```
C:\ProgramData\Datadog\
├── datadog.yaml                                    # Config principal
└── conf.d\
    ├── active_directory.d\
    │   └── conf.yaml                               # Integración AD
    ├── win32_event_log.d\
    │   └── conf.yaml                               # Event Log
    └── windows_performance_counters.d\
        └── conf.yaml                               # Perf Counters
```

---

## Script de verificación final

```powershell
.\tests\verify-agent.ps1
```

Si todo está bien:
```
  PASS    : 15+
  FAIL    : 0
  WARN    : 0

  El agente está funcionando correctamente.
  Verificar en Datadog UI: https://app.datadoghq.com/infrastructure
```

---

## Siguiente paso

Si hay problemas: [07-troubleshooting.md](07-troubleshooting.md)

Lab completado si el agente aparece en la UI de Datadog con métricas.
