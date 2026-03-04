<#
.SYNOPSIS
    Instala el Datadog Agent en vm-ddagent (member server).

.DESCRIPTION
    Descarga e instala el Datadog Agent 7 usando la cuenta de servicio
    de Active Directory svc-datadog.

    PREREQUISITO: El servidor debe estar unido al dominio y svc-datadog
    debe tener todos los permisos del paso 5.

.PARAMETER ApiKey
    API Key de Datadog (32 caracteres hex, requerida)

.PARAMETER Site
    Sitio de Datadog: datadoghq.com (US), datadoghq.eu (EU)

.PARAMETER ServiceAccount
    Cuenta de servicio en formato DOMINIO\usuario

.PARAMETER ServicePassword
    Password de la cuenta de servicio

.PARAMETER DcIp
    IP del Domain Controller (para la integración AD)

.EXAMPLE
    .\03-install-agent.ps1 -ApiKey "abc123def456..." -ServicePassword "DatadogSvc!2024"
    .\03-install-agent.ps1 -ApiKey "abc123def456..." -Site "datadoghq.eu" -ServicePassword "Pass123!"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ApiKey,

    [Parameter(Mandatory = $false)]
    [ValidateSet("datadoghq.com","datadoghq.eu","us3.datadoghq.com","us5.datadoghq.com")]
    [string]$Site = "datadoghq.com",

    [Parameter(Mandatory = $false)]
    [string]$ServiceAccount = "DDLAB\svc-datadog",

    [Parameter(Mandatory = $true)]
    [string]$ServicePassword,

    [Parameter(Mandatory = $false)]
    [string]$DcIp = "10.0.1.4",

    [Parameter(Mandatory = $false)]
    [string]$DomainName = "ddlab.local"
)

#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$tempDir     = "C:\DDInstall"
$msiPath     = "$tempDir\datadog-agent.msi"
$installLog  = "$tempDir\install.log"
$hostname    = "$env:COMPUTERNAME.$DomainName".ToLower()

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Instalando Datadog Agent" -ForegroundColor Cyan
Write-Host "  Site            : $Site" -ForegroundColor Cyan
Write-Host "  Service Account : $ServiceAccount" -ForegroundColor Cyan
Write-Host "  Hostname        : $hostname" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────────────
# PRE-CHECK: Verificar permisos del service account
# ─────────────────────────────────────────────────────────────
Write-Host "--- Verificando pre-requisitos ---" -ForegroundColor Yellow

# Verificar que la cuenta existe en AD
$parts = $ServiceAccount -split "\\"
$domain = $parts[0]; $user = $parts[1]
try {
    $adUser = [ADSI]"WinNT://$domain/$user,user"
    $null = $adUser.Name
    Write-Host "  [OK] Cuenta $ServiceAccount existe en AD" -ForegroundColor Green
} catch {
    Write-Host "  [WARN] No se pudo verificar la cuenta $ServiceAccount" -ForegroundColor Yellow
    Write-Host "         Asegúrate de que fue creada en el DC" -ForegroundColor Yellow
}

# Verificar conectividad Datadog
Write-Host "  Verificando conectividad HTTPS saliente..."
$ddConn = Test-NetConnection -ComputerName "datadoghq.com" -Port 443 -WarningAction SilentlyContinue
if ($ddConn.TcpTestSucceeded) {
    Write-Host "  [OK] Conectividad a datadoghq.com:443" -ForegroundColor Green
} else {
    Write-Host "  [WARN] Sin conectividad a datadoghq.com:443" -ForegroundColor Yellow
    Write-Host "         Verificar NSG de Azure y configuración de proxy" -ForegroundColor Yellow
}

# ─────────────────────────────────────────────────────────────
# PASO 1: Descargar MSI
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Descargando instalador Datadog Agent 7 ---" -ForegroundColor Yellow

New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

$downloadUrl = "https://s3.amazonaws.com/ddagent-windows-stable/datadog-agent-7-latest.amd64.msi"

Write-Host "  URL: $downloadUrl"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$wc = New-Object System.Net.WebClient
$wc.DownloadFile($downloadUrl, $msiPath)

$fileSize = [math]::Round((Get-Item $msiPath).Length / 1MB, 1)
Write-Host "  [OK] Descargado: $msiPath ($fileSize MB)" -ForegroundColor Green

# ─────────────────────────────────────────────────────────────
# PASO 2: Instalar con MSI
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Instalando agente (esto tarda ~1-2 min) ---" -ForegroundColor Yellow

$msiArgs = @(
    "/i",     "`"$msiPath`"",
    "/quiet", "/qn",
    "APIKEY=`"$ApiKey`"",
    "SITE=`"$Site`"",
    "HOSTNAME=`"$hostname`"",
    "DDAGENTUSER_NAME=`"$ServiceAccount`"",
    "DDAGENTUSER_PASSWORD=`"$ServicePassword`"",
    "/l*v",   "`"$installLog`""
)

$proc = Start-Process -FilePath "msiexec.exe" `
    -ArgumentList $msiArgs `
    -Wait -PassThru

switch ($proc.ExitCode) {
    0    { Write-Host "  [OK] Instalación completada exitosamente" -ForegroundColor Green }
    3010 { Write-Host "  [OK] Instalación exitosa (se recomienda reinicio)" -ForegroundColor Yellow }
    default {
        Write-Host "  [ERROR] Código de salida: $($proc.ExitCode)" -ForegroundColor Red
        Write-Host "          Log: $installLog"
        Write-Host "          Últimas líneas con error:"
        Get-Content $installLog -Tail 20 | Where-Object { $_ -match "error" }
        exit 1
    }
}

# ─────────────────────────────────────────────────────────────
# PASO 3: Verificar servicio
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Verificando servicio ---" -ForegroundColor Yellow

Start-Sleep -Seconds 5

$svc = Get-Service -Name "datadogagent" -ErrorAction SilentlyContinue
if ($svc) {
    $svcWmi = Get-WmiObject Win32_Service -Filter "Name='datadogagent'"
    Write-Host "  Servicio  : $($svc.Status)"
    Write-Host "  Cuenta    : $($svcWmi.StartName)"

    if ($svc.Status -ne "Running") {
        Write-Host "  [INFO] Iniciando servicio..." -ForegroundColor Yellow
        Start-Service datadogagent
        Start-Sleep -Seconds 3
        $svc.Refresh()
    }

    if ($svc.Status -eq "Running") {
        Write-Host "  [OK] Servicio datadogagent corriendo" -ForegroundColor Green
    } else {
        Write-Host "  [WARN] Servicio no está corriendo" -ForegroundColor Yellow
    }
}

# ─────────────────────────────────────────────────────────────
# PASO 4: Configurar integraciones básicas
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Configurando integraciones ---" -ForegroundColor Yellow

$confD = "C:\ProgramData\Datadog\conf.d"
$scriptDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

# Habilitar logs en datadog.yaml
$ddYaml = "C:\ProgramData\Datadog\datadog.yaml"
if (Test-Path $ddYaml) {
    $content = Get-Content $ddYaml -Raw
    if ($content -notmatch "logs_enabled:\s*true") {
        $content = $content -replace "# logs_enabled: false", "logs_enabled: true"
        $content = $content -replace "logs_enabled: false", "logs_enabled: true"
        if ($content -notmatch "logs_enabled") {
            $content += "`nlogs_enabled: true`n"
        }
        $content | Set-Content $ddYaml -Encoding UTF8
        Write-Host "  [OK] logs_enabled: true configurado en datadog.yaml" -ForegroundColor Green
    }
}

# Copiar configuraciones si existen en el repo
$integrations = @{
    "active_directory"             = "active_directory.yaml"
    "win32_event_log"              = "win32_event_log.yaml"
    "windows_performance_counters" = "windows_perf_counters.yaml"
}

foreach ($integration in $integrations.Keys) {
    $srcFile = Join-Path $scriptDir "config\datadog\$($integrations[$integration])"
    $dstDir  = "$confD\$integration.d"
    $dstFile = "$dstDir\conf.yaml"

    if (Test-Path $srcFile) {
        New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
        Copy-Item $srcFile $dstFile -Force
        Write-Host "  [OK] Integración '$integration' configurada" -ForegroundColor Green
    } else {
        Write-Host "  [INFO] Config no encontrada para '$integration'" -ForegroundColor Cyan
        Write-Host "          Crear manualmente: $dstFile" -ForegroundColor Gray
    }
}

# ─────────────────────────────────────────────────────────────
# PASO 5: Reiniciar el agente
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Reiniciando agente para aplicar configuración ---" -ForegroundColor Yellow

Restart-Service datadogagent -Force
Start-Sleep -Seconds 5

$svc = Get-Service datadogagent
if ($svc.Status -eq "Running") {
    Write-Host "  [OK] Agente corriendo" -ForegroundColor Green
}

# ─────────────────────────────────────────────────────────────
# RESUMEN FINAL
# ─────────────────────────────────────────────────────────────
$agent = "C:\Program Files\Datadog\Datadog Agent\bin\agent\agent.exe"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "  Instalación completada" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
Write-Host ""
Write-Host "  Archivos de configuración:"
Write-Host "    Config principal : C:\ProgramData\Datadog\datadog.yaml"
Write-Host "    Integraciones    : C:\ProgramData\Datadog\conf.d\"
Write-Host "    Log del agente   : C:\ProgramData\Datadog\logs\agent.log"
Write-Host ""
Write-Host "  Comandos útiles:"
Write-Host "    Estado    : & '$agent' status"
Write-Host "    Diagnóstico: & '$agent' diagnose"
Write-Host "    Check AD  : & '$agent' check active_directory"
Write-Host ""
Write-Host "  Verificar en UI: https://app.datadoghq.com/infrastructure"
Write-Host "  (puede tardar hasta 2 minutos en aparecer)"
Write-Host ""
Write-Host "  IMPORTANTE: Editar C:\ProgramData\Datadog\conf.d\active_directory.d\conf.yaml"
Write-Host "  y reemplazar la IP del DC y las credenciales de bind."
