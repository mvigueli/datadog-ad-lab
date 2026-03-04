<#
.SYNOPSIS
    Verifica que el usuario de servicio de Datadog tiene todos los permisos necesarios.

.PARAMETER Username
    Cuenta a verificar en formato DOMINIO\usuario (ej: CORP\svc-datadog)

.EXAMPLE
    .\verify-permissions.ps1 -Username "CORP\svc-datadog"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Username
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "SilentlyContinue"

# Separar dominio y usuario
if ($Username -match "^(.+)\\(.+)$") {
    $domain   = $matches[1]
    $user     = $matches[2]
} else {
    Write-Error "Formato inválido. Use DOMINIO\usuario (ej: CORP\svc-datadog)"
    exit 1
}

$passed = 0
$failed = 0
$warnings = 0

function Write-Check {
    param([string]$Status, [string]$Message, [string]$Detail = "")
    switch ($Status) {
        "PASS" {
            Write-Host "  [PASS] $Message" -ForegroundColor Green
            $script:passed++
        }
        "FAIL" {
            Write-Host "  [FAIL] $Message" -ForegroundColor Red
            if ($Detail) { Write-Host "         $Detail" -ForegroundColor Gray }
            $script:failed++
        }
        "WARN" {
            Write-Host "  [WARN] $Message" -ForegroundColor Yellow
            if ($Detail) { Write-Host "         $Detail" -ForegroundColor Gray }
            $script:warnings++
        }
        "INFO" {
            Write-Host "  [INFO] $Message" -ForegroundColor Cyan
        }
    }
}

Write-Host ""
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  Verificación de permisos: $Username" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 1: Existencia del usuario en AD
# ─────────────────────────────────────────────────────────────
Write-Host "1. Cuenta de usuario en Active Directory" -ForegroundColor White

try {
    Import-Module ActiveDirectory -ErrorAction Stop
    $adUser = Get-ADUser $user -Properties Enabled, LockedOut, PasswordExpired,
                                             PasswordNeverExpires, DistinguishedName

    if ($adUser.Enabled) {
        Write-Check "PASS" "Cuenta habilitada en AD"
    } else {
        Write-Check "FAIL" "Cuenta DESHABILITADA en AD" "Habilitar con: Enable-ADAccount -Identity $user"
    }

    if ($adUser.LockedOut) {
        Write-Check "FAIL" "Cuenta BLOQUEADA" "Desbloquear con: Unlock-ADAccount -Identity $user"
    } else {
        Write-Check "PASS" "Cuenta no bloqueada"
    }

    if ($adUser.PasswordExpired) {
        Write-Check "FAIL" "Password EXPIRADA" "Resetear password en AD"
    } else {
        Write-Check "PASS" "Password vigente"
    }

    if ($adUser.PasswordNeverExpires) {
        Write-Check "PASS" "Password configurada para no expirar"
    } else {
        Write-Check "WARN" "Password puede expirar" "Configurar: Set-ADUser $user -PasswordNeverExpires `$true"
    }

    Write-Check "INFO" "DN: $($adUser.DistinguishedName)"
} catch [System.Management.Automation.CommandNotFoundException] {
    Write-Check "WARN" "Módulo ActiveDirectory no disponible" "Instalar RSAT para verificación AD completa"
} catch {
    Write-Check "FAIL" "No se encontró el usuario '$user' en AD" $_
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 2: Grupos locales
# ─────────────────────────────────────────────────────────────
Write-Host "2. Membresía en grupos locales" -ForegroundColor White

$requiredGroups = @{
    "Event Log Readers"         = "OBLIGATORIO - leer Event Log"
    "Performance Monitor Users" = "OBLIGATORIO - contadores de rendimiento"
    "Distributed COM Users"     = "RECOMENDADO - WMI remoto"
}

foreach ($groupName in $requiredGroups.Keys) {
    try {
        $group   = [ADSI]"WinNT://./$groupName,group"
        $members = @($group.Invoke("Members")) | ForEach-Object {
            $adsiObj = [ADSI]$_
            "$($adsiObj.Parent.Split('//')[-1])\$($adsiObj.InvokeGet('Name'))"
        }

        $isMember = $members | Where-Object {
            $_ -eq $Username -or
            $_ -like "*\$user" -or
            $_ -eq $user
        }

        if ($isMember) {
            Write-Check "PASS" "Miembro de '$groupName'"
        } else {
            $importance = if ($requiredGroups[$groupName] -match "OBLIGATORIO") { "FAIL" } else { "WARN" }
            Write-Check $importance "NO es miembro de '$groupName'" `
                "Añadir: Add-LocalGroupMember -Group '$groupName' -Member '$Username'"
        }
    } catch {
        Write-Check "WARN" "No se pudo verificar grupo '$groupName'" $_
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 3: Derecho "Log on as a service"
# ─────────────────────────────────────────────────────────────
Write-Host "3. User Rights - Log on as a service" -ForegroundColor White

try {
    $tempFile = [System.IO.Path]::GetTempFileName()
    secedit /export /cfg $tempFile /quiet 2>$null

    $content = Get-Content $tempFile -Raw -ErrorAction SilentlyContinue
    Remove-Item $tempFile -ErrorAction SilentlyContinue

    # secedit almacena SIDs, no nombres de cuenta — buscar por SID
    $ntAcct = New-Object System.Security.Principal.NTAccount($domain, $user)
    $userSid = $ntAcct.Translate([System.Security.Principal.SecurityIdentifier]).Value

    if ($content -match "SeServiceLogonRight\s*=.*$([regex]::Escape($userSid))") {
        Write-Check "PASS" "Tiene derecho 'Log on as a service'"
    } else {
        Write-Check "FAIL" "NO tiene 'Log on as a service'" `
            "Ver docs/05-permisos-member-server.md para instrucciones de asignación"
    }
} catch {
    Write-Check "WARN" "No se pudo verificar 'Log on as a service'" $_
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 4: Acceso WMI
# ─────────────────────────────────────────────────────────────
Write-Host "4. Acceso WMI" -ForegroundColor White

try {
    # Probar acceso a WMI como el usuario actual (verificación básica)
    $os = Get-WmiObject Win32_OperatingSystem -ErrorAction Stop
    Write-Check "PASS" "WMI Win32_OperatingSystem accesible"

    $cpu = Get-WmiObject Win32_Processor -ErrorAction Stop
    Write-Check "PASS" "WMI Win32_Processor accesible"

    $perf = Get-WmiObject Win32_PerfRawData_PerfOS_Memory -ErrorAction Stop
    Write-Check "PASS" "WMI Performance Data accesible"
} catch {
    Write-Check "FAIL" "Error accediendo WMI" $_
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 5: Acceso a Event Log
# ─────────────────────────────────────────────────────────────
Write-Host "5. Acceso a Event Log" -ForegroundColor White

$eventLogs = @("System", "Application", "Security")
foreach ($logName in $eventLogs) {
    try {
        $log = Get-EventLog -LogName $logName -Newest 1 -ErrorAction Stop
        Write-Check "PASS" "Event Log '$logName' accesible"
    } catch {
        if ($_ -match "Access is denied") {
            Write-Check "FAIL" "ACCESO DENEGADO a Event Log '$logName'" `
                "Verificar membresía en 'Event Log Readers'"
        } else {
            Write-Check "WARN" "No se pudo leer '$logName': $_"
        }
    }
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 6: Acceso a Performance Counters
# ─────────────────────────────────────────────────────────────
Write-Host "6. Acceso a Performance Counters" -ForegroundColor White

try {
    $counter = Get-Counter -Counter "\Processor(_Total)\% Processor Time" -ErrorAction Stop
    Write-Check "PASS" "Performance Counter CPU accesible (valor: $([math]::Round($counter.CounterSamples[0].CookedValue, 1))%)"
} catch {
    Write-Check "FAIL" "Error accediendo Performance Counters" `
        "Verificar membresía en 'Performance Monitor Users'"
}

try {
    $memCounter = Get-Counter -Counter "\Memory\Available MBytes" -ErrorAction Stop
    Write-Check "PASS" "Performance Counter Memory accesible ($([math]::Round($memCounter.CounterSamples[0].CookedValue)) MB disponibles)"
} catch {
    Write-Check "WARN" "Error accediendo contador de memoria" $_
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# CHECK 7: Servicio Datadog
# ─────────────────────────────────────────────────────────────
Write-Host "7. Estado del servicio Datadog Agent" -ForegroundColor White

$svc = Get-Service -Name "datadogagent" -ErrorAction SilentlyContinue
if ($svc) {
    if ($svc.Status -eq "Running") {
        Write-Check "PASS" "Servicio 'datadogagent' corriendo"
    } else {
        Write-Check "FAIL" "Servicio 'datadogagent' NO está corriendo (Estado: $($svc.Status))" `
            "Iniciar con: Start-Service datadogagent"
    }

    # Verificar que usa la cuenta correcta
    $svcWmi = Get-WmiObject Win32_Service -Filter "Name='datadogagent'" -ErrorAction SilentlyContinue
    if ($svcWmi) {
        $svcAccount = $svcWmi.StartName
        Write-Check "INFO" "Cuenta de servicio: $svcAccount"
        if ($svcAccount -like "*$user*" -or $svcAccount -eq "LocalSystem") {
            Write-Check "PASS" "Servicio configurado con cuenta apropiada"
        } else {
            Write-Check "WARN" "Servicio usa cuenta diferente a la verificada" `
                "Esperado: $Username, Actual: $svcAccount"
        }
    }
} else {
    Write-Check "WARN" "Servicio 'datadogagent' no encontrado" `
        "El agente no está instalado. Ejecutar 03-install-agent.ps1"
}

Write-Host ""

# ─────────────────────────────────────────────────────────────
# RESUMEN FINAL
# ─────────────────────────────────────────────────────────────
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  RESUMEN" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  PASS    : $passed" -ForegroundColor Green
Write-Host "  FAIL    : $failed" -ForegroundColor $(if ($failed -gt 0) { "Red" } else { "Green" })
Write-Host "  WARN    : $warnings" -ForegroundColor $(if ($warnings -gt 0) { "Yellow" } else { "Green" })
Write-Host ""

if ($failed -eq 0 -and $warnings -eq 0) {
    Write-Host "  Todos los permisos están correctamente configurados." -ForegroundColor Green
    Write-Host "  El agente Datadog debería funcionar correctamente." -ForegroundColor Green
} elseif ($failed -eq 0) {
    Write-Host "  Los permisos obligatorios están OK." -ForegroundColor Green
    Write-Host "  Revisar las advertencias para configuración óptima." -ForegroundColor Yellow
} else {
    Write-Host "  HAY PERMISOS FALTANTES que impedirán el correcto" -ForegroundColor Red
    Write-Host "  funcionamiento del agente. Resolver los FAIL primero." -ForegroundColor Red
    Write-Host ""
    Write-Host "  Ejecutar: .\scripts\windows\02-set-permissions.ps1 -Username '$user' -Domain '$domain'"
}

Write-Host ""
