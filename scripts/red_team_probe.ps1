param(
  [string]$VercelBaseUrl = "",
  [switch]$RunAdbProbes,
  [string]$AdbDeviceId = ""
)

$ProjectId = "ascendant-quest-436416-q7"
$RtdbUrl = "https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app"
$Passed = 0
$Failed = 0

function Report-Result {
  param([string]$Name, [bool]$Blocked, [string]$Detail)
  if ($Blocked) {
    $script:Passed++
    Write-Host "[PASS - BLOCKED] $Name -> $Detail" -ForegroundColor Green
  } else {
    $script:Failed++
    Write-Host "[FAIL - EXPOSED] $Name -> $Detail" -ForegroundColor Red
  }
}

Write-Host "=== Nisaba Live Red-Team Security Probe ===" -ForegroundColor Cyan

# 1. Unauthenticated Firestore Read: users
try {
  $r = Invoke-WebRequest -Uri "https://firestore.googleapis.com/v1/projects/$ProjectId/databases/(default)/documents/users" -Method GET -ErrorAction Stop
  Report-Result "Firestore Unauth Read (users)" $false "HTTP $($r.StatusCode)"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  Report-Result "Firestore Unauth Read (users)" ($code -eq 403 -or $code -eq 401) "HTTP $code"
}

# 2. Unauthenticated Firestore Read: security_events
try {
  $r = Invoke-WebRequest -Uri "https://firestore.googleapis.com/v1/projects/$ProjectId/databases/(default)/documents/security_events" -Method GET -ErrorAction Stop
  Report-Result "Firestore Unauth Read (security_events)" $false "HTTP $($r.StatusCode)"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  Report-Result "Firestore Unauth Read (security_events)" ($code -eq 403 -or $code -eq 401) "HTTP $code"
}

# 3. Unauthenticated Firestore Write: app_config/global (Maintenance hijack attempt)
try {
  $body = '{"fields":{"maintenanceMode":{"booleanValue":true}}}'
  $r = Invoke-WebRequest -Uri "https://firestore.googleapis.com/v1/projects/$ProjectId/databases/(default)/documents/app_config/global" -Method PATCH -ContentType "application/json" -Body $body -ErrorAction Stop
  Report-Result "Firestore Unauth Write (app_config/global)" $false "HTTP $($r.StatusCode)"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  Report-Result "Firestore Unauth Write (app_config/global)" ($code -eq 403 -or $code -eq 401) "HTTP $code"
}

# 4. Unauthenticated RTDB Read: relay_messages
try {
  $r = Invoke-WebRequest -Uri "$RtdbUrl/relay_messages.json" -Method GET -ErrorAction Stop
  Report-Result "RTDB Unauth Read (relay_messages)" $false "HTTP $($r.StatusCode)"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  Report-Result "RTDB Unauth Read (relay_messages)" ($code -eq 401 -or $code -eq 403) "HTTP $code"
}

# 5. Unauthenticated RTDB Write: users_public_keys hijack
try {
  $r = Invoke-WebRequest -Uri "$RtdbUrl/users_public_keys/fake_victim.json" -Method PUT -ContentType "application/json" -Body '"-----BEGIN PUBLIC KEY-----ATTACK"' -ErrorAction Stop
  Report-Result "RTDB Unauth Write (users_public_keys)" $false "HTTP $($r.StatusCode)"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  Report-Result "RTDB Unauth Write (users_public_keys)" ($code -eq 401 -or $code -eq 403) "HTTP $code"
}

# 6. Optional Vercel Relay & Admin API Probes
if ($VercelBaseUrl -ne "" -and $VercelBaseUrl -notmatch "<your-vercel-url>") {
  $base = $VercelBaseUrl.TrimEnd('/')
  foreach ($ep in @(
    @{ Path = "/api/admin"; Body = '{"action":"get_auth_stats"}'; Name = "Vercel Admin API (No Auth)" },
    @{ Path = "/api/send-push"; Body = '{"token":"fake","title":"x","body":"y"}'; Name = "Vercel Push Relay (No Auth)" }
  )) {
    try {
      $r = Invoke-WebRequest -Uri "$base$($ep.Path)" -Method POST -ContentType "application/json" -Body $ep.Body -ErrorAction Stop
      Report-Result $ep.Name $false "HTTP $($r.StatusCode)"
    } catch {
      $resp = $_.Exception.Response
      if ($null -eq $resp) {
        Write-Host "[WARN - UNREACHABLE] $($ep.Name) -> $($_.Exception.Message)" -ForegroundColor Yellow
      } else {
        $code = $resp.StatusCode.value__
        Report-Result $ep.Name ($code -eq 401 -or $code -eq 403) "HTTP $code"
      }
    }
  }
} elseif ($VercelBaseUrl -match "<your-vercel-url>") {
  Write-Host "[SKIP] Vercel probes skipped: replace <your-vercel-url> with your actual Vercel domain." -ForegroundColor Yellow
}

# 7. Optional Android ADB Deep Link Injection Fuzzing
if ($RunAdbProbes) {
  $targetDevice = $AdbDeviceId
  if ($targetDevice -eq "") {
    $devices = adb devices | Select-String "^\S+\s+device$" | ForEach-Object { ($_ -split "\s+")[0] }
    if ($devices -is [array] -and $devices.Count -gt 0) {
      $targetDevice = $devices[0]
    } elseif ($devices -is [string] -and $devices -ne "") {
      $targetDevice = $devices
    }
  }
  if ($targetDevice -ne "") {
    Write-Host "Sending malformed Deep Link via ADB to device '$targetDevice'..." -ForegroundColor Yellow
    adb -s $targetDevice shell am start -a android.intent.action.VIEW -d "qqqq://group/../../users/victim" | Out-Null
    Write-Host "[INFO] Malformed deep link dispatched to $targetDevice. Check Admin Dashboard -> Security Monitor for 'invalid_deep_link'." -ForegroundColor Cyan
  } else {
    Write-Host "[WARN] No connected ADB device found." -ForegroundColor Yellow
  }
}

Write-Host ""
Write-Host "Summary: $Passed blocked / $Failed exposed" -ForegroundColor Cyan
if ($Failed -gt 0) { exit 1 }

