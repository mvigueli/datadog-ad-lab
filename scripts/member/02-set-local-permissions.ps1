<#
.SYNOPSIS
    Asigna permisos locales al usuario svc-datadog en el member server.

.DESCRIPTION
    Configura los 4 permisos necesarios para el Datadog Agent en vm-ddagent:
      1. Grupo local: Event Log Readers
      2. Grupo local: Performance Monitor Users
      3. WMI Namespace: Root\CIMv2 (Enable + Remote Enable + ReadSecurity)
      4. User Right: Log on as a service (SeServiceLogonRight)

    IMPORTANTE: Ejecutar en vm-ddagent DESPUÉS de unir al dominio.

.PARAMETER Domain
    NetBIOS name del dominio (ej: DDLAB)

.PARAMETER ServiceUser
    SAMAccountName del usuario de servicio (ej: svc-datadog)

.EXAMPLE
    .\02-set-local-permissions.ps1 -Domain "DDLAB" -ServiceUser "svc-datadog"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Domain = "DDLAB",

    [Parameter(Mandatory = $false)]
    [string]$ServiceUser = "svc-datadog"
)

#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "SilentlyContinue"

$fullUser = "$Domain\$ServiceUser"
$passed   = 0
$failed   = 0

function Write-Step { param([string]$Msg)
    Write-Host "`n--- $Msg ---" -ForegroundColor Yellow
}
function Write-OK { param([string]$Msg)
    Write-Host "  [OK] $Msg" -ForegroundColor Green
    $script:passed++
}
function Write-Fail { param([string]$Msg, [string]$Detail = "")
    Write-Host "  [ERROR] $Msg" -ForegroundColor Red
    if ($Detail) { Write-Host "          $Detail" -ForegroundColor Gray }
    $script:failed++
}

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Configurando permisos para $fullUser" -ForegroundColor Cyan
Write-Host "  Servidor: $env:COMPUTERNAME" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan

# ─────────────────────────────────────────────────────────────
# PERMISO 1: Event Log Readers
# ─────────────────────────────────────────────────────────────
Write-Step "1/4 Event Log Readers"

try {
    $group   = [ADSI]"WinNT://./Event Log Readers,group"
    $members = @($group.Invoke("Members")) | ForEach-Object {
        $adsi = [ADSI]$_
        "$($adsi.InvokeGet("Name"))"
    }

    if ($members -contains $ServiceUser) {
        Write-OK "Ya es miembro de 'Event Log Readers'"
    } else {
        $group.Add("WinNT://$Domain/$ServiceUser,user")
        Write-OK "Añadido a 'Event Log Readers'"
    }
} catch {
    # Intentar con Add-LocalGroupMember (PowerShell 5.1+)
    try {
        Add-LocalGroupMember -Group "Event Log Readers" -Member $fullUser -ErrorAction Stop
        Write-OK "Añadido a 'Event Log Readers' (via Add-LocalGroupMember)"
    } catch {
        Write-Fail "No se pudo añadir a 'Event Log Readers'" $_
    }
}

# ─────────────────────────────────────────────────────────────
# PERMISO 2: Performance Monitor Users
# ─────────────────────────────────────────────────────────────
Write-Step "2/4 Performance Monitor Users"

try {
    $group = [ADSI]"WinNT://./Performance Monitor Users,group"
    $members = @($group.Invoke("Members")) | ForEach-Object {
        ([ADSI]$_).InvokeGet("Name")
    }

    if ($members -contains $ServiceUser) {
        Write-OK "Ya es miembro de 'Performance Monitor Users'"
    } else {
        $group.Add("WinNT://$Domain/$ServiceUser,user")
        Write-OK "Añadido a 'Performance Monitor Users'"
    }
} catch {
    try {
        Add-LocalGroupMember -Group "Performance Monitor Users" -Member $fullUser -ErrorAction Stop
        Write-OK "Añadido a 'Performance Monitor Users' (via Add-LocalGroupMember)"
    } catch {
        Write-Fail "No se pudo añadir a 'Performance Monitor Users'" $_
    }
}

# ─────────────────────────────────────────────────────────────
# PERMISO 3: WMI Namespace Root\CIMv2
# ─────────────────────────────────────────────────────────────
Write-Step "3/4 WMI Namespace Security (Root\CIMv2)"

try {
    # Obtener SID del usuario de dominio
    $ntAccount = New-Object System.Security.Principal.NTAccount($Domain, $ServiceUser)
    $sid = $ntAccount.Translate([System.Security.Principal.SecurityIdentifier])

    # Obtener SD via Invoke-WmiMethod (GetSD directo no funciona en WS2022)
    $wmiSec    = Get-WmiObject -Namespace "root\cimv2" -Class "__SystemSecurity"
    $getResult = Invoke-WmiMethod -InputObject $wmiSec -Name "GetSD"

    # Parsear con RawSecurityDescriptor de .NET (evita Win32_SecurityDescriptorHelper)
    $rawSD = New-Object System.Security.AccessControl.RawSecurityDescriptor($getResult.SD, 0)

    # Crear ACE: WBEM_ENABLE(0x01) + WBEM_REMOTE_ACCESS(0x20) + READ_CONTROL(0x20000)
    $ace = New-Object System.Security.AccessControl.CommonAce(
        [System.Security.AccessControl.AceFlags]::ContainerInherit,
        [System.Security.AccessControl.AceQualifier]::AccessAllowed,
        (0x00000001 -bor 0x00000020 -bor 0x00020000),
        $sid, $false, $null
    )
    $rawSD.DiscretionaryAcl.InsertAce($rawSD.DiscretionaryAcl.Count, $ace)

    # Convertir a byte[] explícito y aplicar via Invoke-WmiMethod
    $newBinarySD = [byte[]]::new($rawSD.BinaryLength)
    $rawSD.GetBinaryForm($newBinarySD, 0)
    $setResult = Invoke-WmiMethod -InputObject $wmiSec -Name "SetSD" -ArgumentList @(,$newBinarySD)

    if ($setResult.ReturnValue -eq 0) {
        Write-OK "Permisos WMI Root\CIMv2 configurados (Enable+Remote+ReadSec)"
        Write-Host "          Nota: Los cambios aplican en la próxima conexión WMI" -ForegroundColor Gray
    } else {
        Write-Fail "SetSD retornó código: $($setResult.ReturnValue)" `
                   "Configurar manualmente: Win+R → wmimgmt.msc → Ver docs/05-permisos-member-server.md"
    }
} catch {
    Write-Fail "No se pudieron configurar permisos WMI via script" `
               "Configurar manualmente: Win+R → wmimgmt.msc → Ver docs/05-permisos-member-server.md"
}

# ─────────────────────────────────────────────────────────────
# PERMISO 4: Log on as a service (SeServiceLogonRight)
# ─────────────────────────────────────────────────────────────
Write-Step "4/4 Log on as a service"

try {
    $tempInf = [System.IO.Path]::GetTempFileName() + ".inf"
    $tempSdb = [System.IO.Path]::GetTempFileName() + ".sdb"

    # Resolver la cuenta a SID — secedit almacena SIDs, no nombres de cuenta
    $ntAccount = New-Object System.Security.Principal.NTAccount($Domain, $ServiceUser)
    $sid = $ntAccount.Translate([System.Security.Principal.SecurityIdentifier]).Value

    # Exportar política de seguridad actual
    secedit /export /cfg $tempInf /quiet 2>$null

    $content = Get-Content $tempInf -Raw -Encoding Unicode

    # Verificar si ya tiene el privilegio (buscar por SID)
    if ($content -match "SeServiceLogonRight\s*=.*$([regex]::Escape($sid))") {
        Write-OK "'$fullUser' ya tiene 'Log on as a service'"
    } else {
        # Añadir el SID al privilegio (formato correcto: *S-1-5-21-...)
        if ($content -match "(SeServiceLogonRight\s*=\s*)(.+)") {
            $currentRight = $matches[2].Trim()
            $newRight     = "$currentRight,*$sid"
            $content      = $content -replace "SeServiceLogonRight\s*=\s*.+",
                                              "SeServiceLogonRight = $newRight"
        } elseif ($content -match "\[Privilege Rights\]") {
            $content = $content -replace "\[Privilege Rights\]",
                "[Privilege Rights]`nSeServiceLogonRight = *$sid"
        }

        $content | Set-Content $tempInf -Encoding Unicode

        secedit /configure /db $tempSdb /cfg $tempInf /areas USER_RIGHTS /quiet 2>$null
        gpupdate /force 2>$null

        Write-OK "'Log on as a service' asignado a '$fullUser'"
    }
} catch {
    Write-Fail "No se pudo configurar 'Log on as a service'" `
               "Configurar manualmente: Win+R → secpol.msc → Local Policies → User Rights Assignment"
} finally {
    Remove-Item $tempInf, $tempSdb -ErrorAction SilentlyContinue
}

# ─────────────────────────────────────────────────────────────
# RESUMEN
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  RESUMEN" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  OK    : $passed" -ForegroundColor Green
Write-Host "  ERROR : $failed" -ForegroundColor $(if ($failed -gt 0) { "Red" } else { "Green" })
Write-Host ""

if ($failed -eq 0) {
    Write-Host "  Todos los permisos configurados correctamente." -ForegroundColor Green
    Write-Host ""
    Write-Host "  Verificar con:"
    Write-Host "    .\tests\verify-permissions.ps1 -Username '$fullUser'"
    Write-Host ""
    Write-Host "  Siguiente paso: instalar el agente"
    Write-Host "    .\scripts\member\03-install-agent.ps1 -ApiKey 'TU_API_KEY'"
} else {
    Write-Host "  Hay errores. Revisar docs/05-permisos-member-server.md" -ForegroundColor Yellow
    Write-Host "  para instrucciones de configuración manual." -ForegroundColor Yellow
}
