<#
.SYNOPSIS
    Verifica que el Datadog Agent está correctamente instalado y funcionando.

.DESCRIPTION
    Realiza checks de:
    - Estado del servicio
    - Conectividad con Datadog Cloud
    - Checks activos (AD, Event Log, Performance Counters)
    - Últimas entradas del log del agente

.EXAMPLE
    .\verify-agent.ps1
    .\verify-agent.ps1 -Verbose
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "SilentlyContinue"

$agentBin = "C:\Program Files\Datadog\Datadog Agent\bin\agent\agent.exe"
$agentLog = "C:\ProgramData\Datadog\logs\agent.log"
$agentConf = "C:\ProgramData\Datadog\datadog.yaml"

$passed  = 0
$failed  = 0
$warnings = 0

function Write-Check {
    param([string]$Status, [string]$Message, [string]$Detail = "")
    switch ($Status) {
        "PASS" { Write-Host "  [PASS] $Message" -ForegroundColor Green;  $script:passed++ }
        "FAIL" { Write-Host "  [FAIL] $Message" -ForegroundColor Red;    $script:failed++
                 if ($Detail) { Write-Host "         $Detail" -ForegroundColor Gray } }
        "WARN" { Write-Host "  [WARN] $Message" -ForegroundColor Yellow; $script:warnings++
                 if ($Detail) { Write-Host "         $Detail" -ForegroundColor Gray } }
        "INFO" { Write-Host "  [INFO] $Message" -ForegroundColor Cyan }
    }
}

Write-Host ""
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  Verificación del Datadog Agent" -ForegroundColor Cyan
Write-Host "  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────────────
# 1. INSTALACIÓN
# ─────────────────────────────────────────────────────────────
Write-Host "1. Instalación del agente" -ForegroundColor White

if (Test-Path $agentBin) {
    Write-Check "PASS" "Binario del agente encontrado"

    # Obtener versión
    $version = & $agentBin version 2>$null
    if ($version) {
        Write-Check "INFO" "Versión: $($version | Select-Object -First 1)"
    }
} else {
    Write-Check "FAIL" "Binario no encontrado en '$agentBin'" `
        "El agente no está instalado. Ejecutar 03-install-agent.ps1"
}

if (Test-Path $agentConf) {
    Write-Check "PASS" "Archivo de configuración encontrado"

    # Verificar que la API key está configurada
    $conf = Get-Content $agentConf -Raw
    if ($conf -match "api_key:\s*[a-f0-9]{32}") {
        Write-Check "PASS" "API Key configurada"
    } elseif ($conf -match "api_key:\s*TU_API_KEY") {
        Write-Check "FAIL" "API Key NO configurada (tiene valor de ejemplo)" `
            "Editar $agentConf y configurar api_key real"
    } else {
        Write-Check "WARN" "No se pudo verificar la API Key"
    }
} else {
    Write-Check "FAIL" "Archivo de configuración no encontrado: $agentConf"
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# 2. SERVICIO DE WINDOWS
# ─────────────────────────────────────────────────────────────
Write-Host "2. Servicios de Windows" -ForegroundColor White

$services = @{
    "datadogagent"         = "Core Agent (OBLIGATORIO)"
    "datadog-process-agent" = "Process Agent"
    "datadog-trace-agent"  = "Trace Agent"
}

foreach ($svcName in $services.Keys) {
    $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.Status -eq "Running") {
            Write-Check "PASS" "$($services[$svcName]) - Corriendo"
        } else {
            $level = if ($svcName -eq "datadogagent") { "FAIL" } else { "WARN" }
            Write-Check $level "$($services[$svcName]) - Estado: $($svc.Status)"
        }
    } else {
        if ($svcName -eq "datadogagent") {
            Write-Check "FAIL" "Servicio principal NO instalado: $svcName"
        }
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# 3. CONECTIVIDAD DE RED
# ─────────────────────────────────────────────────────────────
Write-Host "3. Conectividad de red" -ForegroundColor White

$endpoints = @{
    "datadoghq.com"               = 443
    "intake.logs.datadoghq.com"   = 443
    "api.datadoghq.com"           = 443
}

foreach ($host in $endpoints.Keys) {
    $port = $endpoints[$host]
    $result = Test-NetConnection -ComputerName $host -Port $port -WarningAction SilentlyContinue
    if ($result.TcpTestSucceeded) {
        Write-Check "PASS" "Conectividad a $host`:$port"
    } else {
        Write-Check "FAIL" "NO hay conectividad a $host`:$port" `
            "Verificar firewall y proxy corporativo"
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# 4. STATUS DEL AGENTE
# ─────────────────────────────────────────────────────────────
Write-Host "4. Status del agente" -ForegroundColor White

if (Test-Path $agentBin) {
    $status = & $agentBin status 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Check "PASS" "Comando 'agent status' ejecutado correctamente"

        # Buscar información clave en el status
        $statusText = $status -join "`n"

        if ($statusText -match "Running checks") {
            Write-Check "PASS" "Checks activos detectados"
        }

        if ($statusText -match "No API key") {
            Write-Check "FAIL" "API Key no válida o no configurada"
        }

        if ($statusText -match "Cannot connect to the forwarder") {
            Write-Check "FAIL" "No puede conectar con el forwarder de Datadog"
        }
    } else {
        Write-Check "WARN" "No se pudo obtener status del agente (puede estar iniciando)"
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# 5. CHECKS CONFIGURADOS
# ─────────────────────────────────────────────────────────────
Write-Host "5. Checks de integración" -ForegroundColor White

$confD = "C:\ProgramData\Datadog\conf.d"
$checksToVerify = @{
    "active_directory"              = "Integración Active Directory"
    "win32_event_log"               = "Windows Event Log"
    "windows_performance_counters"  = "Performance Counters"
}

foreach ($checkName in $checksToVerify.Keys) {
    $confFile = "$confD\$checkName.d\conf.yaml"
    if (Test-Path $confFile) {
        $confContent = Get-Content $confFile -Raw

        # Verificar que no tiene valores de placeholder
        if ($confContent -match "TU_PASSWORD_AQUI|TU_API_KEY") {
            Write-Check "WARN" "$($checksToVerify[$checkName]) - conf.yaml tiene valores de ejemplo" `
                "Editar $confFile con valores reales"
        } else {
            Write-Check "PASS" "$($checksToVerify[$checkName]) - configurado"

            # Ejecutar el check si el agente está disponible
            if (Test-Path $agentBin) {
                $checkResult = & $agentBin check $checkName 2>&1
                if ($LASTEXITCODE -eq 0 -and ($checkResult -join " ") -notmatch "Error|Exception") {
                    Write-Check "PASS" "$($checksToVerify[$checkName]) - check ejecutado OK"
                } else {
                    Write-Check "WARN" "$($checksToVerify[$checkName]) - check con advertencias" `
                        "Ejecutar manualmente: agent check $checkName"
                }
            }
        }
    } else {
        Write-Check "WARN" "$($checksToVerify[$checkName]) - conf.yaml no encontrado" `
            "Crear: $confFile"
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# 6. LOGS DEL AGENTE
# ─────────────────────────────────────────────────────────────
Write-Host "6. Logs del agente (últimos errores)" -ForegroundColor White

if (Test-Path $agentLog) {
    Write-Check "PASS" "Archivo de log existe"

    $recentErrors = Get-Content $agentLog -Tail 200 |
        Where-Object { $_ -match " ERROR " -or $_ -match " CRITICAL " } |
        Select-Object -Last 5

    if ($recentErrors.Count -eq 0) {
        Write-Check "PASS" "Sin errores recientes en el log"
    } else {
        Write-Check "WARN" "$($recentErrors.Count) error(es) reciente(s) en log"
        $recentErrors | ForEach-Object {
            Write-Host "    $_" -ForegroundColor Gray
        }
    }

    # Verificar que el agente está reportando
    $recentActivity = Get-Content $agentLog -Tail 50 |
        Where-Object { $_ -match (Get-Date -Format "yyyy-MM-dd") }

    if ($recentActivity.Count -gt 0) {
        Write-Check "PASS" "Log tiene actividad reciente (hoy)"
    } else {
        Write-Check "WARN" "No hay actividad en el log de hoy" `
            "El agente puede no estar reportando"
    }
} else {
    Write-Check "WARN" "Archivo de log no encontrado: $agentLog"
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# RESUMEN
# ─────────────────────────────────────────────────────────────
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  RESUMEN" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  PASS    : $passed" -ForegroundColor Green
Write-Host "  FAIL    : $failed" -ForegroundColor $(if ($failed -gt 0) { "Red" } else { "Green" })
Write-Host "  WARN    : $warnings" -ForegroundColor $(if ($warnings -gt 0) { "Yellow" } else { "Green" })
Write-Host ""

if ($failed -eq 0) {
    Write-Host "  El agente está funcionando correctamente." -ForegroundColor Green
    Write-Host "  Verificar en Datadog UI: https://app.datadoghq.com/infrastructure" -ForegroundColor Cyan
} else {
    Write-Host "  Hay problemas que deben resolverse." -ForegroundColor Red
    Write-Host "  Ver docs/03-troubleshooting.md para soluciones." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Diagnóstico completo: & '$agentBin' diagnose"
Write-Host ""
