# Run in PowerShell as Administrator on the boy's PC:
#   powershell -ExecutionPolicy Bypass -File .\Install-GameClock.ps1 -Kid bear -SkipUsers Brendan
# -Kid is eagle, bear or lion. -SkipUsers lists Windows accounts that are never signed out (parents).
param(
  [Parameter(Mandatory = $true)][ValidateSet("eagle", "bear", "lion")][string]$Kid,
  [string[]]$SkipUsers = @()
)

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host "Open PowerShell with 'Run as administrator' and run this again." -ForegroundColor Red; exit 1
}

$dir = Join-Path $env:ProgramData "GameClock"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Copy-Item -Force (Join-Path $PSScriptRoot "GameClockAgent.ps1") $dir

# Only administrators and SYSTEM may change the agent.
icacls $dir /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" | Out-Null

$skip = if ($SkipUsers.Count) { " -SkipUsers " + (($SkipUsers | ForEach-Object { "'$_'" }) -join ",") } else { "" }
$argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\GameClockAgent.ps1`" -Kid $Kid$skip"
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argLine
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
$prin = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName "GameClock" -Action $action -Trigger $trigger -Settings $settings -Principal $prin -Force | Out-Null
Start-ScheduledTask -TaskName "GameClock"

Write-Host "Game Clock agent installed for $Kid and running." -ForegroundColor Green
Write-Host "The boy's Windows account must be a Standard user, or he can remove the agent."
Write-Host "Log: $dir\agent.log"
