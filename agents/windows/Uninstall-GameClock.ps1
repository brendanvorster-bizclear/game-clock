# Run in PowerShell as Administrator.
Unregister-ScheduledTask -TaskName "GameClock" -Confirm:$false -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*GameClockAgent.ps1*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Remove-Item -Recurse -Force (Join-Path $env:ProgramData "GameClock") -ErrorAction SilentlyContinue
Write-Host "Game Clock agent removed."
