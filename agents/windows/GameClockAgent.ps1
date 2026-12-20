# Game Clock lock agent for Windows. Runs as SYSTEM from a scheduled task.
# Checks the Game Clock database every 30 seconds. When this boy is locked
# (by a parent, or by reaching his daily limit with auto lock on), it signs
# him out of Windows after a 60 second warning period.
param(
  [Parameter(Mandatory = $true)][string]$Kid,
  [string]$DbUrl = "https://game-clock-e0a8c-default-rtdb.asia-southeast1.firebasedatabase.app",
  [string[]]$SkipUsers = @(),
  [int]$DefaultCap = 150
)

$ErrorActionPreference = "SilentlyContinue"
$Log = Join-Path $PSScriptRoot "agent.log"
function Write-Log($m) { "$(Get-Date -Format s) $m" | Out-File -Append -FilePath $Log -Encoding utf8 }

function Get-Json($path) {
  Invoke-RestMethod -Uri "$DbUrl/$path.json" -TimeoutSec 15 -ErrorAction Stop
}

function Get-NzDay {
  $nz = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "New Zealand Standard Time")
  $nz.ToString("yyyy-MM-dd")
}

function Test-Locked {
  $lock = Get-Json "locks/$Kid"
  if ($lock -and $lock.on -eq $true) { return $true }
  $cfg = Get-Json "cfg"
  if ($cfg -and $cfg.auto -eq $false) { return $false }
  $cap = $DefaultCap
  if ($cfg -and $cfg.cap) { $cap = [double]$cfg.cap }
  if ($cfg -and $cfg.kids -and $cfg.kids.$Kid -and $cfg.kids.$Kid.cap) { $cap = [double]$cfg.kids.$Kid.cap }
  $stop = 180
  if ($cfg -and $cfg.hardStop) { $stop = [double]$cfg.hardStop }
  $today = Get-NzDay
  if ($cfg -and $cfg.extra -and $cfg.extra.$today -and $cfg.extra.$today.$Kid) { $x = [double]$cfg.extra.$today.$Kid; $cap += $x; $stop += $x }
  if ($stop -lt $cap) { $stop = $cap }
  $sessions = Get-Json "days/$(Get-NzDay)/$Kid"
  $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $usedMs = 0
  if ($sessions) {
    foreach ($p in $sessions.PSObject.Properties) {
      $s = $p.Value
      if ($null -ne $s.s) {
        $end = if ($null -ne $s.e) { [double]$s.e } else { $nowMs }
        $usedMs += $end - [double]$s.s
      }
    }
  }
  return (($usedMs / 60000) -ge $stop)
}

function Get-KidSessions {
  # Interactive Windows sessions owned by anyone not on the skip list.
  $out = @()
  foreach ($p in Get-CimInstance Win32_Process -Filter "Name='explorer.exe'") {
    $o = Invoke-CimMethod -InputObject $p -MethodName GetOwner
    if ($o.User -and ($SkipUsers -notcontains $o.User)) { $out += [pscustomobject]@{ User = $o.User; Id = $p.SessionId } }
  }
  $out | Sort-Object Id -Unique
}

function Invoke-SignOut($sess) {
  $logoff = Join-Path $env:WINDIR "System32\logoff.exe"
  if (Test-Path $logoff) { & $logoff $sess.Id; Write-Log "signed out $($sess.User) (session $($sess.Id))"; return }
  # Fallback when logoff.exe is missing: forced sign-out of the interactive user.
  Invoke-CimMethod -ClassName Win32_OperatingSystem -MethodName Win32Shutdown -Arguments @{ Flags = 4 } | Out-Null
  Write-Log "forced sign-out (fallback) for $($sess.User)"
}

Write-Log "agent started for $Kid"
$lockedSince = $null
while ($true) {
  try {
    if (Test-Locked) {
      if (-not $lockedSince) { $lockedSince = Get-Date; Write-Log "lock seen" }
      elseif (((Get-Date) - $lockedSince).TotalSeconds -ge 60) {
        foreach ($s in Get-KidSessions) { Invoke-SignOut $s }
      }
    } else { $lockedSince = $null }
  } catch {
    # No network or no answer: leave the computer as it is and try again.
  }
  Start-Sleep -Seconds 30
}
