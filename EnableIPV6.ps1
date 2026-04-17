#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Enables IPv6 on Windows by modifying the registry.

.DESCRIPTION
    This script modifies the Windows Registry key:
    HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters
    to enable IPv6 on all network adapters and tunnel interfaces.

    The DisabledComponents DWORD controls which IPv6 components are active:
      0x00 (0)   - Enable all IPv6 components (recommended)
      0xFF (255) - Disable all IPv6 components
      0x20 (32)  - Prefer IPv4 over IPv6 (components still active)

.NOTES
    - Requires Administrator privileges.
    - A system restart is required for changes to take effect.
    - Run: Set-ExecutionPolicy RemoteSigned -Scope Process
      if script execution is blocked.
#>

# ── Configuration ────────────────────────────────────────────────────────────
$RegistryPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"
$ValueName    = "DisabledComponents"
$EnableValue  = 0   # 0x00 = all IPv6 components ON

# ── Backup current value ─────────────────────────────────────────────────────
function Backup-RegistryValue {
    param (
        [string]$Path,
        [string]$Name
    )
    try {
        $existing = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
        if ($null -ne $existing) {
            $backupFile = "$env:USERPROFILE\Desktop\IPv6_Registry_Backup_$(Get-Date -Format 'yyyyMMdd_HHmmss').reg"
            $regPath = $Path -replace "HKLM:\\", "HKEY_LOCAL_MACHINE\"
            reg export $regPath.Replace("\", "\") $backupFile /y 2>$null
            Write-Host "[BACKUP] Current value of '$Name': $($existing.$Name)" -ForegroundColor Cyan
            Write-Host "[BACKUP] Registry backup attempted at: $backupFile" -ForegroundColor Cyan
        } else {
            Write-Host "[INFO] '$Name' value does not currently exist — no backup needed." -ForegroundColor Yellow
        }
    } catch {
        Write-Warning "Could not back up registry value: $_"
    }
}

# ── Main ─────────────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "   Windows IPv6 Enabler (Registry)        " -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Check for admin
$currentPrincipal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "This script must be run as Administrator. Right-click PowerShell and select 'Run as Administrator'."
    exit 1
}

# Ensure the registry path exists
if (-not (Test-Path $RegistryPath)) {
    Write-Host "[INFO] Registry path not found. Creating: $RegistryPath" -ForegroundColor Yellow
    try {
        New-Item -Path $RegistryPath -Force | Out-Null
        Write-Host "[OK] Registry path created." -ForegroundColor Green
    } catch {
        Write-Error "Failed to create registry path: $_"
        exit 1
    }
} else {
    Write-Host "[OK] Registry path exists." -ForegroundColor Green
}

# Backup existing value
Backup-RegistryValue -Path $RegistryPath -Name $ValueName

# Set DisabledComponents to 0 (enable all IPv6)
try {
    Set-ItemProperty -Path $RegistryPath -Name $ValueName -Value $EnableValue -Type DWord -Force
    $verify = (Get-ItemProperty -Path $RegistryPath -Name $ValueName).$ValueName
    if ($verify -eq $EnableValue) {
        Write-Host ""
        Write-Host "[SUCCESS] IPv6 has been enabled (DisabledComponents = $verify)." -ForegroundColor Green
    } else {
        Write-Warning "Value was set but verification returned: $verify (expected $EnableValue)."
    }
} catch {
    Write-Error "Failed to set registry value: $_"
    exit 1
}

# Also ensure IPv6 is enabled on all network adapters via netsh (belt-and-suspenders)
Write-Host ""
Write-Host "[INFO] Enabling IPv6 on all network adapters via netsh..." -ForegroundColor Cyan
try {
    $adapters = Get-NetAdapter | Where-Object { $_.Status -eq "Up" }
    foreach ($adapter in $adapters) {
        $adapterName = $adapter.Name
        $result = netsh interface ipv6 set interface "$adapterName" enabled 2>&1
        Write-Host "  Adapter '$adapterName': $result" -ForegroundColor Gray
    }
} catch {
    Write-Warning "Could not configure adapters via netsh (non-fatal): $_"
}

# Summary
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host " Registry Change Summary" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host " Path  : $RegistryPath"
Write-Host " Key   : $ValueName"
Write-Host " Value : $EnableValue (0x00 = All IPv6 components enabled)"
Write-Host ""
Write-Host " *** A SYSTEM RESTART IS REQUIRED to apply changes. ***" -ForegroundColor Yellow
Write-Host ""

# Optional: prompt to restart
$restart = Read-Host "Would you like to restart now? (Y/N)"
if ($restart -match "^[Yy]$") {
    Write-Host "Restarting in 10 seconds... Press Ctrl+C to cancel." -ForegroundColor Red
    Start-Sleep -Seconds 10
    Restart-Computer -Force
} else {
    Write-Host "Restart skipped. Please restart manually for changes to take effect." -ForegroundColor Yellow
}