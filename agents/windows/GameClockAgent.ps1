# Game Clock lock agent for Windows. Runs as SYSTEM from a scheduled task.
# Asks the Game Clock checker every 30 seconds. When this boy is locked
# (by a parent, or by reaching his daily limit with auto lock on), it signs
# him out of Windows after a 60 second warning period.
param(
  [Parameter(Mandatory = $true)][string]$Kid,
  [string]$StatusUrl = "https://game-clock.brendanvorster.workers.dev/status",
  [string[]]$SkipUsers = @(),
  [int]$Unused = 0
)

$ErrorActionPreference = "SilentlyContinue"
$Log = Join-Path $PSScriptRoot "agent.log"
function Write-Log($m) { "$(Get-Date -Format s) $m" | Out-File -Append -FilePath $Log -Encoding utf8 }

function Test-Locked {
  # The Game Clock checker on Cloudflare works out the lock (manual lock, or the day's stop time reached).
  $r = Invoke-RestMethod -Uri "$StatusUrl/$Kid" -TimeoutSec 15 -ErrorAction Stop
  return ($r.locked -eq $true)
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
