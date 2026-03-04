<#
.SYNOPSIS
    Une vm-ddagent al dominio de Active Directory.

.DESCRIPTION
    Verifica la conectividad con el DC, configura el DNS si es necesario
    y une el servidor al dominio. El servidor se reiniciará automáticamente.

.PARAMETER DomainName
    Nombre DNS del dominio (ej: ddlab.local)

.PARAMETER DomainAdmin
    Cuenta de Domain Admin en formato DOMINIO\usuario

.PARAMETER DomainPassword
    Password del Domain Admin

.PARAMETER DcIp
    IP privada del Domain Controller

.EXAMPLE
    .\01-join-domain.ps1 -DomainName "ddlab.local" -DomainAdmin "DDLAB\azureadmin" -DomainPassword "TuPassword"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$DomainName = "ddlab.local",

    [Parameter(Mandatory = $true)]
    [string]$DomainAdmin,

    [Parameter(Mandatory = $true)]
    [string]$DomainPassword,

    [Parameter(Mandatory = $false)]
    [string]$DcIp = "10.0.1.4"
)

#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Uniendo servidor al dominio AD" -ForegroundColor Cyan
Write-Host "  Dominio : $DomainName" -ForegroundColor Cyan
Write-Host "  DC IP   : $DcIp" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────────────
# PASO 1: Verificar DNS
# ─────────────────────────────────────────────────────────────
Write-Host "--- Verificando configuración DNS ---" -ForegroundColor Yellow

$dnsServers = (Get-DnsClientServerAddress -AddressFamily IPv4 |
    Where-Object { $_.ServerAddresses.Count -gt 0 }).ServerAddresses

Write-Host "     DNS configurados: $($dnsServers -join ', ')"

if ($dnsServers -notcontains $DcIp) {
    Write-Host "[INFO] DNS primario no apunta al DC. Configurando..." -ForegroundColor Yellow
    $nic = Get-NetAdapter | Where-Object { $_.Status -eq "Up" } | Select-Object -First 1
    Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex `
        -ServerAddresses $DcIp,"168.63.129.16"
    Clear-DnsClientCache
    Write-Host "[OK] DNS actualizado: primario=$DcIp secundario=168.63.129.16" -ForegroundColor Green
} else {
    Write-Host "[OK] DNS primario ya apunta al DC ($DcIp)" -ForegroundColor Green
}

# ─────────────────────────────────────────────────────────────
# PASO 2: Verificar conectividad con el DC
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Verificando conectividad con el DC ---" -ForegroundColor Yellow

$ports = @{
    389 = "LDAP"
    88  = "Kerberos"
    445 = "SMB"
}

$allOk = $true
foreach ($port in $ports.Keys) {
    $result = Test-NetConnection -ComputerName $DcIp -Port $port -WarningAction SilentlyContinue
    if ($result.TcpTestSucceeded) {
        Write-Host "[OK] DC:$port ($($ports[$port])) accesible" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] DC:$port ($($ports[$port])) NO accesible" -ForegroundColor Red
        $allOk = $false
    }
}

if (-not $allOk) {
    Write-Error "No hay conectividad con el DC en $DcIp. Verificar que vm-dc01 está encendido y el DC está promovido."
}

# ─────────────────────────────────────────────────────────────
# PASO 3: Verificar resolución DNS del dominio
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Verificando resolución DNS del dominio ---" -ForegroundColor Yellow

try {
    $dnsResult = Resolve-DnsName -Name $DomainName -Server $DcIp -ErrorAction Stop
    Write-Host "[OK] $DomainName resuelve a: $($dnsResult.IP4Address)" -ForegroundColor Green
} catch {
    Write-Host "[WARN] No se pudo resolver $DomainName via DNS" -ForegroundColor Yellow
    Write-Host "       Continuando de todas formas (puede funcionar con IP directa)"
}

# ─────────────────────────────────────────────────────────────
# PASO 4: Unir al dominio
# ─────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "--- Uniendo al dominio $DomainName ---" -ForegroundColor Yellow
Write-Host "    El servidor se REINICIARÁ automáticamente."
Write-Host ""

$secPwd  = ConvertTo-SecureString $DomainPassword -AsPlainText -Force
$domCred = New-Object System.Management.Automation.PSCredential($DomainAdmin, $secPwd)

Add-Computer `
    -DomainName $DomainName `
    -Credential $domCred `
    -Restart `
    -Force

# Este punto no se alcanza — el servidor reinicia
Write-Host "Reiniciando..."
