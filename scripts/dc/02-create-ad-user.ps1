<#
.SYNOPSIS
    Crea el usuario de servicio svc-datadog en Active Directory.

.DESCRIPTION
    Crea la OU ServiceAccounts y el usuario svc-datadog con
    configuración adecuada para una cuenta de servicio.

.PARAMETER Password
    Password para svc-datadog (mínimo 12 chars)

.PARAMETER DomainName
    Nombre DNS del dominio (ej: ddlab.local)

.EXAMPLE
    .\02-create-ad-user.ps1 -Password "M0n1t0rLab2026!"
    .\02-create-ad-user.ps1 -Password "M0n1t0rLab2026!" -DomainName "corp.local"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Password,

    [Parameter(Mandatory = $false)]
    [string]$DomainName = "ddlab.local"
)

#Requires -Modules ActiveDirectory
#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Construir DN del dominio desde el nombre DNS
$domainDN = ($DomainName.Split('.') | ForEach-Object { "DC=$_" }) -join ","
$ouPath   = "OU=ServiceAccounts,$domainDN"

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Creando usuario de servicio Datadog" -ForegroundColor Cyan
Write-Host "  Dominio : $DomainName" -ForegroundColor Cyan
Write-Host "  Usuario : svc-datadog" -ForegroundColor Cyan
Write-Host "  OU      : $ouPath" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────────────
# Importar módulo AD
# ─────────────────────────────────────────────────────────────
Import-Module ActiveDirectory -ErrorAction Stop

# ─────────────────────────────────────────────────────────────
# PASO 1: Crear OU ServiceAccounts si no existe
# ─────────────────────────────────────────────────────────────
Write-Host "--- Verificando OU ServiceAccounts ---" -ForegroundColor Yellow

try {
    Get-ADOrganizationalUnit -Identity $ouPath -ErrorAction Stop | Out-Null
    Write-Host "[OK] OU ya existe: $ouPath" -ForegroundColor Green
} catch [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException] {
    Write-Host "     Creando OU ServiceAccounts..."
    New-ADOrganizationalUnit `
        -Name                             "ServiceAccounts" `
        -Path                             $domainDN `
        -Description                      "Cuentas de servicio - NO eliminar sin aprobacion" `
        -ProtectedFromAccidentalDeletion  $true
    Write-Host "[OK] OU creada: $ouPath" -ForegroundColor Green
}

# ─────────────────────────────────────────────────────────────
# PASO 2: Crear usuario svc-datadog
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Creando usuario svc-datadog ---" -ForegroundColor Yellow

$existingUser = Get-ADUser -Filter "SamAccountName -eq 'svc-datadog'" -ErrorAction SilentlyContinue

if ($existingUser) {
    Write-Host "[WARN] El usuario svc-datadog ya existe" -ForegroundColor Yellow
    $confirm = Read-Host "¿Actualizar la password? (s/n)"
    if ($confirm -eq 's') {
        $secPwd = ConvertTo-SecureString $Password -AsPlainText -Force
        Set-ADAccountPassword -Identity "svc-datadog" -NewPassword $secPwd -Reset
        Write-Host "[OK] Password actualizada" -ForegroundColor Green
    }
} else {
    $secPwd = ConvertTo-SecureString $Password -AsPlainText -Force

    New-ADUser `
        -SamAccountName       "svc-datadog" `
        -UserPrincipalName    "svc-datadog@$DomainName" `
        -Name                 "svc-datadog" `
        -GivenName            "DD" `
        -Surname              "SvcAcct" `
        -DisplayName          "DD Service Account" `
        -Description          "Cuenta de servicio para Datadog Agent. NO eliminar." `
        -Path                 $ouPath `
        -AccountPassword      $secPwd `
        -Enabled              $true `
        -PasswordNeverExpires $true `
        -CannotChangePassword $true

    Write-Host "[OK] Usuario svc-datadog creado en $ouPath" -ForegroundColor Green
}

# ─────────────────────────────────────────────────────────────
# PASO 3: Configurar atributos adicionales
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Configurando atributos de seguridad ---" -ForegroundColor Yellow

# Asegurar que password nunca expira
Set-ADUser -Identity "svc-datadog" `
    -PasswordNeverExpires $true `
    -CannotChangePassword $true

# Configurar logon hours (permitir 24/7)
$logonHours = [byte[]](,0xFF * 21)
Set-ADUser -Identity "svc-datadog" -Replace @{ logonHours = $logonHours }

Write-Host "[OK] Password nunca expira configurado" -ForegroundColor Green
Write-Host "[OK] Horario de inicio de sesión: 24/7" -ForegroundColor Green

# ─────────────────────────────────────────────────────────────
# VERIFICACIÓN FINAL
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Verificación ---" -ForegroundColor Yellow

$user = Get-ADUser "svc-datadog" -Properties *
Write-Host ""
Write-Host "Usuario creado:" -ForegroundColor Cyan
Write-Host "  SAMAccountName    : $($user.SamAccountName)"
Write-Host "  UPN               : $($user.UserPrincipalName)"
Write-Host "  DN                : $($user.DistinguishedName)"
Write-Host "  Habilitado        : $($user.Enabled)"
Write-Host "  PwdNeverExpires   : $($user.PasswordNeverExpires)"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "  Listo. Siguiente paso:" -ForegroundColor Green
Write-Host "  Ir a vm-ddagent y unirlo al dominio" -ForegroundColor Green
Write-Host "  docs/04-join-member-server.md" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
