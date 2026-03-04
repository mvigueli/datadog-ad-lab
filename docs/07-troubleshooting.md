# Troubleshooting — Problemas frecuentes

## Comandos de diagnóstico rápido

```powershell
$agent = "C:\Program Files\Datadog\Datadog Agent\bin\agent\agent.exe"

& $agent status          # Estado general
& $agent diagnose        # Diagnóstico de conectividad
& $agent config          # Ver configuración activa
& $agent check active_directory
& $agent check win32_event_log
& $agent check windows_performance_counters
```

---

## Problema 1: El servicio no inicia (Error 1069)

### Síntoma
```
Get-Service datadogagent → Status: Stopped
Event ID 7038 en System Event Log:
"The datadogagent service was unable to log on as DDLAB\svc-datadog
with the currently configured password..."
```

### Causa A: Password incorrecta en el servicio

```powershell
# Actualizar la password en el servicio
$svc = Get-WmiObject Win32_Service -Filter "Name='datadogagent'"
$result = $svc.Change($null,$null,$null,$null,$null,$null,
                       "DDLAB\svc-datadog","NuevaPassword",$null,$null,$null)

if ($result.ReturnValue -eq 0) {
    Write-Host "[OK] Password actualizada"
    Start-Service datadogagent
} else {
    Write-Host "[ERROR] Código: $($result.ReturnValue)"
}
```

### Causa B: La cuenta está bloqueada en AD

```powershell
# Verificar desde el DC (vm-dc01)
Get-ADUser "svc-datadog" -Properties LockedOut, BadLogonCount |
    Select-Object SamAccountName, LockedOut, BadLogonCount

# Desbloquear si está bloqueada
Unlock-ADAccount -Identity "svc-datadog"
```

### Causa C: Falta "Log on as a service"

```powershell
# Verificar el permiso
$tempFile = "$env:TEMP\seccheck.inf"
secedit /export /cfg $tempFile /quiet
$content = Get-Content $tempFile -Raw
if ($content -match "SeServiceLogonRight.*svc-datadog") {
    Write-Host "[OK] Permiso existe"
} else {
    Write-Host "[FAIL] Falta Log on as a service"
    Write-Host "       Ver docs/05-permisos-member-server.md → Permiso 4"
}
Remove-Item $tempFile -ErrorAction SilentlyContinue
```

---

## Problema 2: El host no aparece en Datadog UI

### Síntoma
El servicio está `Running` pero después de 5 minutos el host no aparece
en https://app.datadoghq.com/infrastructure

### Diagnóstico

```powershell
# Verificar conectividad HTTPS saliente
Test-NetConnection -ComputerName "datadoghq.com" -Port 443
# TcpTestSucceeded debe ser True

# Diagnóstico completo del agente
$agent = "C:\Program Files\Datadog\Datadog Agent\bin\agent\agent.exe"
& $agent diagnose
```

### Causa A: API Key incorrecta

```powershell
# Ver la API key configurada (solo los últimos 4 caracteres)
Get-Content "C:\ProgramData\Datadog\datadog.yaml" |
    Select-String "api_key" |
    ForEach-Object { $_ -replace "(?<=.{8}).+(?=.{4}$)", "****" }
```

### Causa B: NSG de Azure bloqueando el puerto 443

```powershell
# Desde vm-ddagent:
Test-NetConnection -ComputerName "intake.logs.datadoghq.com" -Port 443
Test-NetConnection -ComputerName "api.datadoghq.com" -Port 443

# Si falla, revisar el NSG en Azure:
# Portal → nsg-ddlab-servers → Outbound security rules
# Debe haber una regla Allow para TCP 443 hacia Internet
```

### Causa C: Proxy corporativo

```yaml
# Añadir en C:\ProgramData\Datadog\datadog.yaml:
proxy:
  http: http://proxy.corp:8080
  https: http://proxy.corp:8080
  no_proxy:
    - localhost
    - 127.0.0.1
```

---

## Problema 3: Check active_directory falla

### Síntoma
```
$ agent check active_directory
Error: LDAP_INVALID_CREDENTIALS / Access denied to LDAP
```

### Diagnóstico

```powershell
# Probar conexión LDAP manualmente
$domain    = "ddlab.local"
$user      = "svc-datadog@ddlab.local"
$password  = "DatadogSvc!2024"

$entry     = New-Object System.DirectoryServices.DirectoryEntry(
                 "LDAP://10.0.1.4",
                 $user,
                 $password
             )
$searcher  = New-Object System.DirectoryServices.DirectorySearcher($entry)
$searcher.Filter = "(objectClass=domain)"
$result    = $searcher.FindOne()

if ($result) {
    Write-Host "[OK] LDAP bind exitoso: $($result.Path)"
} else {
    Write-Host "[FAIL] No se pudo conectar via LDAP"
}
```

### Causas frecuentes

1. **IP del DC incorrecta en conf.yaml** — verificar que `host: 10.0.1.4`
2. **DN del bind_dn incorrecto** — debe ser el DN completo:
   `CN=svc-datadog,OU=ServiceAccounts,DC=ddlab,DC=local`
3. **Password incorrecta** — la password en conf.yaml debe coincidir exactamente
4. **Firewall en el DC bloqueando LDAP 389**:
   ```powershell
   # Desde vm-ddagent:
   Test-NetConnection -ComputerName 10.0.1.4 -Port 389
   ```

---

## Problema 4: Performance Counters inaccesibles

### Síntoma
```
CollectionError: (0x80070005) Access is denied
WMI query failed: Access denied
```

### Solución A: Verificar grupo

```powershell
Get-LocalGroupMember -Group "Performance Monitor Users" |
    Where-Object { $_.Name -like "*svc-datadog*" }
# Debe aparecer DDLAB\svc-datadog
```

### Solución B: Reconstruir cache de performance counters

```powershell
# Ejecutar como Administrador
cd "$env:SystemRoot\System32"
lodctr /r
winmgmt /resyncperf

# Reiniciar el servicio de WMI
Restart-Service winmgmt
Restart-Service datadogagent
```

### Solución C: Verificar permiso WMI

```powershell
# Test básico de acceso WMI
try {
    Get-WmiObject -Class Win32_OperatingSystem -ErrorAction Stop | Out-Null
    Write-Host "[OK] WMI accesible"
} catch {
    Write-Host "[FAIL] WMI error: $_"
    Write-Host "       Configurar permisos via wmimgmt.msc"
    Write-Host "       Ver docs/05-permisos-member-server.md → Permiso 3"
}
```

---

## Problema 5: El servidor no se une al dominio

### Síntoma
```
Add-Computer : Computer 'vm-ddagent' failed to join domain 'ddlab.local'.
Error: The specified domain either does not exist or could not be contacted.
```

### Diagnóstico

```powershell
# 1. Verificar configuración DNS
Get-DnsClientServerAddress -AddressFamily IPv4 |
    Select-Object InterfaceAlias, ServerAddresses
# DNS primario debe ser 10.0.1.4

# 2. Verificar que el DC está accesible
Test-NetConnection -ComputerName 10.0.1.4 -Port 389

# 3. Verificar resolución DNS del dominio
Resolve-DnsName "ddlab.local" -Server 10.0.1.4
```

### Solución: Configurar DNS manualmente si es necesario

```powershell
# Si el DNS no apunta al DC:
$nic = Get-NetAdapter | Where-Object { $_.Status -eq "Up" } | Select-Object -First 1
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex `
    -ServerAddresses "10.0.1.4","168.63.129.16"

# Verificar que el DC ya fue promovido
# (Si el DC aún no fue promovido, el paso 2 está incompleto)
```

---

## Verificación rápida global

```powershell
# Ejecutar el script de verificación completo
.\tests\verify-permissions.ps1 -Username "DDLAB\svc-datadog"
.\tests\verify-agent.ps1
```

---

## Ver logs del agente

```powershell
# Log principal
Get-Content "C:\ProgramData\Datadog\logs\agent.log" -Tail 100

# Filtrar solo errores
Get-Content "C:\ProgramData\Datadog\logs\agent.log" |
    Where-Object { $_ -match " ERROR | CRITICAL " } |
    Select-Object -Last 20

# Log en tiempo real (Ctrl+C para parar)
Get-Content "C:\ProgramData\Datadog\logs\agent.log" -Tail 20 -Wait
```

### Aumentar nivel de log para debug

```yaml
# En C:\ProgramData\Datadog\datadog.yaml:
log_level: debug
```

```powershell
# Aplicar cambio
Restart-Service datadogagent
```

> Recuerda volver a `log_level: info` después de depurar —
> el modo debug genera mucho volumen en el log.
