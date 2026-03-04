<#
.SYNOPSIS
    Promueve vm-dc01 como Domain Controller de un nuevo bosque AD.

.DESCRIPTION
    Instala el rol AD DS y promueve el servidor como DC del dominio ddlab.local.
    El servidor se reiniciará automáticamente al finalizar.

.PARAMETER DomainName
    Nombre DNS del dominio (ej: ddlab.local)

.PARAMETER NetbiosName
    Nombre NetBIOS del dominio (ej: DDLAB)

.PARAMETER DsrmPassword
    Password del modo de restauración DSRM. Diferente a la password del admin.

.EXAMPLE
    .\01-promote-dc.ps1 -DomainName "ddlab.local" -NetbiosName "DDLAB"
    .\01-promote-dc.ps1 -DomainName "corp.local" -NetbiosName "CORP" -DsrmPassword "DsrmPass!2024"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$DomainName = "ddlab.local",

    [Parameter(Mandatory = $false)]
    [string]$NetbiosName = "DDLAB",

    [Parameter(Mandatory = $false)]
    [string]$DsrmPassword = "DsrmRestore!2024"
)

#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Promoción de Domain Controller" -ForegroundColor Cyan
Write-Host "  Dominio: $DomainName" -ForegroundColor Cyan
Write-Host "  NetBIOS: $NetbiosName" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "ADVERTENCIA: El servidor se reiniciará automáticamente." -ForegroundColor Yellow
Write-Host "Guarda el DSRM password en un lugar seguro: $DsrmPassword" -ForegroundColor Yellow
Write-Host ""

$confirm = Read-Host "¿Continuar? (s/n)"
if ($confirm -ne 's') {
    Write-Host "Cancelado." -ForegroundColor Yellow
    exit 0
}

# ─────────────────────────────────────────────────────────────
# PASO 1: Instalar el rol AD-Domain-Services
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Instalando rol AD-Domain-Services ---" -ForegroundColor Yellow

$feature = Get-WindowsFeature -Name AD-Domain-Services
if ($feature.Installed) {
    Write-Host "[OK] Rol AD DS ya está instalado" -ForegroundColor Green
} else {
    Write-Host "Instalando AD DS (esto tarda 1-2 minutos)..."
    $result = Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools

    if ($result.Success) {
        Write-Host "[OK] Rol AD DS instalado correctamente" -ForegroundColor Green
    } else {
        Write-Error "No se pudo instalar el rol AD DS: $($result.ExitCode)"
    }
}

# ─────────────────────────────────────────────────────────────
# PASO 2: Importar módulo ADDSDeployment
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Importando módulo ADDSDeployment ---" -ForegroundColor Yellow

Import-Module ADDSDeployment -ErrorAction Stop
Write-Host "[OK] Módulo ADDSDeployment cargado" -ForegroundColor Green

# ─────────────────────────────────────────────────────────────
# PASO 3: Promover el servidor como DC del nuevo bosque
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Promoviendo servidor como Domain Controller ---" -ForegroundColor Yellow
Write-Host "    Este proceso reiniciará el servidor automáticamente."
Write-Host ""

$secureDsrm = ConvertTo-SecureString $DsrmPassword -AsPlainText -Force

Install-ADDSForest `
    -DomainName                $DomainName `
    -DomainNetbiosName         $NetbiosName `
    -DomainMode                "WinThreshold" `
    -ForestMode                "WinThreshold" `
    -InstallDns `
    -DatabasePath              "C:\Windows\NTDS" `
    -LogPath                   "C:\Windows\NTDS" `
    -SysvolPath                "C:\Windows\SYSVOL" `
    -SafeModeAdministratorPassword $secureDsrm `
    -Force

# Este punto no se alcanza porque el servidor se reinicia
Write-Host "Reiniciando..." -ForegroundColor Yellow
