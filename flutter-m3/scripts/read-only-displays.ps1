# Read-only Windows diagnostics: no registry edits, no display-mode changes.
$ErrorActionPreference = 'Continue'
Write-Host '[DISPLAY] Win32_DesktopMonitor'
Get-CimInstance Win32_DesktopMonitor | Select-Object Name, PNPDeviceID, ScreenWidth, ScreenHeight | Format-List
Write-Host '[DISPLAY] VideoController'
Get-CimInstance Win32_VideoController | Select-Object Name, VideoModeDescription, DriverVersion | Format-List
Write-Host '[DISPLAY] Display adapters (PNP)'
Get-PnpDevice -Class Display | Select-Object FriendlyName, Status | Format-Table -AutoSize
Write-Host '[NOTE] WMI screen-count fields may not match connected active monitors. App uses EnumDisplayMonitors.'
