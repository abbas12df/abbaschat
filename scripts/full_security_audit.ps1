param(
  [string]$VercelBaseUrl = "https://vercel-relay-steel-xi.vercel.app",
  [string]$AdbDeviceId = "",
  [switch]$SkipFlutterTests
)

$ErrorActionPreference = "Continue"
$ProjectId = "ascendant-quest-436416-q7"
$RtdbUrl = "https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app"
$Passed = 0
$Failed = 0
$Warnings = 0

function Report-Check {
  param([string]$Category, [string]$Name, [bool]$Blocked, [string]$Detail)
  if ($Blocked) {
    $script:Passed++
    Write-Host "  [PASS] [$Category] $Name -> $Detail" -ForegroundColor Green
  } else {
    $script:Failed++
    Write-Host "  [FAIL] [$Category] $Name -> $Detail" -ForegroundColor Red
  }
}

function Report-Warn {
  param([string]$Category, [string]$Name, [string]$Detail)
  $script:Warnings++
  Write-Host "  [WARN] [$Category] $Name -> $Detail" -ForegroundColor Yellow
}

function Invoke-HttpProbe {
  param(
    [string]$Url,
    [string]$Method = "GET",
    [hashtable]$Headers = @{},
    [string]$Body = ""
  )
  try {
    $params = @{
      Uri = $Url
      Method = $Method
      Headers = $Headers
      ErrorAction = "Stop"
      TimeoutSec = 15
    }
    if ($Body -ne "") {
      $params["ContentType"] = "application/json"
      $params["Body"] = $Body
    }
    $resp = Invoke-WebRequest @params
    return @{ Code = [int]$resp.StatusCode; Body = $resp.Content; Error = "" }
  } catch {
    $r = $_.Exception.Response
    if ($null -eq $r) {
      return @{ Code = 0; Body = ""; Error = $_.Exception.Message }
    }
    return @{ Code = [int]$r.StatusCode.value__; Body = ""; Error = $_.Exception.Message }
  }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "       NISABA FULL-STACK SECURITY AUDIT & PEN-TEST          " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# ------------------------------------------------------------
# LAYER 1: Firestore Security Rules Matrix
# ------------------------------------------------------------
Write-Host "`n[1/6] Firestore Security Rules Matrix..." -ForegroundColor Yellow
$fsBase = "https://firestore.googleapis.com/v1/projects/$ProjectId/databases/(default)/documents"

foreach ($col in @("users", "security_events", "groups", "chats", "admin_logs")) {
  $res = Invoke-HttpProbe -Url "$fsBase/$col" -Method "GET"
  Report-Check "Firestore" "Unauth Read ($col)" ($res.Code -eq 403 -or $res.Code -eq 401) "HTTP $($res.Code)"
}

$w1 = Invoke-HttpProbe -Url "$fsBase/app_config/global" -Method "PATCH" -Body '{"fields":{"maintenanceMode":{"booleanValue":true}}}'
Report-Check "Firestore" "Maintenance Hijack (app_config/global)" ($w1.Code -eq 403 -or $w1.Code -eq 401) "HTTP $($w1.Code)"

$w2 = Invoke-HttpProbe -Url "$fsBase/users/attacker_uid" -Method "PATCH" -Body '{"fields":{"isBanned":{"booleanValue":false},"role":{"stringValue":"admin"}}}'
Report-Check "Firestore" "Fake Admin/User Write (users)" ($w2.Code -eq 403 -or $w2.Code -eq 401) "HTTP $($w2.Code)"

$w3 = Invoke-HttpProbe -Url "$fsBase/security_events/fake_event" -Method "PATCH" -Body '{"fields":{"type":{"stringValue":"spoof"}}}'
Report-Check "Firestore" "Log Injection (security_events)" ($w3.Code -eq 403 -or $w3.Code -eq 401) "HTTP $($w3.Code)"

# ------------------------------------------------------------
# LAYER 2: Firebase Realtime Database (RTDB) Matrix
# ------------------------------------------------------------
Write-Host "`n[2/6] Firebase Realtime Database Rules Matrix..." -ForegroundColor Yellow
foreach ($node in @("relay_messages", "delivery_receipts", "status", "typing")) {
  $res = Invoke-HttpProbe -Url "$RtdbUrl/$node.json" -Method "GET"
  Report-Check "RTDB" "Unauth Read ($node)" ($res.Code -eq 401 -or $res.Code -eq 403) "HTTP $($res.Code)"
}

$rw1 = Invoke-HttpProbe -Url "$RtdbUrl/users_public_keys/victim_uid.json" -Method "PUT" -Body '"-----BEGIN PUBLIC KEY-----ATTACK"'
Report-Check "RTDB" "MITM Public Key Hijack (users_public_keys)" ($rw1.Code -eq 401 -or $rw1.Code -eq 403) "HTTP $($rw1.Code)"

$rw2 = Invoke-HttpProbe -Url "$RtdbUrl/relay_messages/victim_uid/msg_attack.json" -Method "PUT" -Body '{"sender_id":"attacker","payload":{},"timestamp":123456}'
Report-Check "RTDB" "Unauth Relay Message Injection" ($rw2.Code -eq 401 -or $rw2.Code -eq 403) "HTTP $($rw2.Code)"

# ------------------------------------------------------------
# LAYER 3: Vercel Serverless Relay & Admin API Hardening
# ------------------------------------------------------------
Write-Host "`n[3/6] Vercel Serverless API Hardening ($VercelBaseUrl)..." -ForegroundColor Yellow
$base = $VercelBaseUrl.TrimEnd('/')
$forgedJwt = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJlbWFpbCI6ImFiYmJhc3dyMUBnbWFpbC5jb20iLCJlbWFpbF92ZXJpZmllZCI6dHJ1ZX0.forged_sig"

$v1 = Invoke-HttpProbe -Url "$base/api/admin" -Method "POST" -Body '{"action":"get_auth_stats"}'
Report-Check "Vercel" "Admin API No-Auth POST" ($v1.Code -eq 401 -or $v1.Code -eq 403) "HTTP $($v1.Code)"

$v2 = Invoke-HttpProbe -Url "$base/api/admin" -Method "POST" -Headers @{ "Authorization" = "Bearer $forgedJwt" } -Body '{"action":"get_auth_stats"}'
Report-Check "Vercel" "Admin API Forged Admin JWT" ($v2.Code -eq 401 -or $v2.Code -eq 403) "HTTP $($v2.Code)"

$v3 = Invoke-HttpProbe -Url "$base/api/admin" -Method "GET"
Report-Check "Vercel" "Admin API Method Enforcement (GET)" ($v3.Code -eq 405) "HTTP $($v3.Code)"

$v4 = Invoke-HttpProbe -Url "$base/api/send-push" -Method "POST" -Body '{"targetToken":"fake","title":"x","body":"y"}'
Report-Check "Vercel" "Push Relay No-Auth / No-Secret POST" ($v4.Code -eq 401 -or $v4.Code -eq 403) "HTTP $($v4.Code)"

$v5 = Invoke-HttpProbe -Url "$base/api/send-push" -Method "POST" -Headers @{ "Authorization" = "Bearer $forgedJwt"; "x-relay-key" = "wrong_secret_guess" } -Body '{"targetToken":"fake","title":"x","body":"y"}'
Report-Check "Vercel" "Push Relay Wrong Secret + Forged JWT" ($v5.Code -eq 401 -or $v5.Code -eq 403) "HTTP $($v5.Code)"

$v6 = Invoke-HttpProbe -Url "$base/api/send-push" -Method "GET"
Report-Check "Vercel" "Push Relay Method Enforcement (GET)" ($v6.Code -eq 405) "HTTP $($v6.Code)"

# ------------------------------------------------------------
# LAYER 4: Android USB Device Audit & Deep-Link Fuzzing
# ------------------------------------------------------------
Write-Host "`n[4/6] Android USB Device Audit & Deep-Link Fuzzing..." -ForegroundColor Yellow
$sdkAdb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
$adbExe = if (Test-Path $sdkAdb) { $sdkAdb } else { "adb" }

$rawDevices = & $adbExe devices 2>$null | Select-String "^\S+\s+device$" | ForEach-Object { ($_ -split "\s+")[0] }
$targetDevice = $AdbDeviceId
if ($targetDevice -eq "") {
  if ($rawDevices -is [array] -and $rawDevices.Count -ge 1) {
    $targetDevice = $rawDevices[0]
  } elseif ($rawDevices -is [string] -and $rawDevices -ne "") {
    $targetDevice = $rawDevices
  }
}

if ($targetDevice -ne "") {
  Write-Host "  Target USB Device: $targetDevice" -ForegroundColor Cyan
  $pkgPath = & $adbExe -s $targetDevice shell pm path com.example.qqqq 2>$null
  if ($pkgPath) {
    $dump = & $adbExe -s $targetDevice shell dumpsys package com.example.qqqq 2>$null | Out-String
    $isDebuggable = $dump -match "DEBUGGABLE"
    $allowsBackup = $dump -match "ALLOW_BACKUP"
    if ($isDebuggable) {
      Report-Warn "Android" "Package Flags" "DEBUGGABLE flag present (expected for debug builds; ensure release build disables it)"
    } else {
      Report-Check "Android" "Package Non-Debuggable" $true "DEBUGGABLE not set"
    }
    if ($allowsBackup) {
      Report-Warn "Android" "Backup Flag" "ALLOW_BACKUP is enabled in manifest (consider android:allowBackup='false' for E2EE keys)"
    } else {
      Report-Check "Android" "Backup Disabled" $true "ALLOW_BACKUP disabled"
    }

    $fuzzLinks = @(
      "qqqq://group/../../admin_override",
      "qqqq://group/<script>alert(1)</script>",
      "https://qqqq.app/join/..%2F..%2Fetc%2Fpasswd",
      "https://qqqq.app/join/@invalid!#$"
    )
    foreach ($link in $fuzzLinks) {
      & $adbExe -s $targetDevice shell am start -a android.intent.action.VIEW -d "`"$link`"" com.example.qqqq 2>$null | Out-Null
      Start-Sleep -Milliseconds 700
    }
    $pidAfter = & $adbExe -s $targetDevice shell pidof com.example.qqqq 2>$null
    Report-Check "Android" "App Survived Malformed Deep-Link Fuzzing" ($null -ne $pidAfter -and "$pidAfter".Trim() -ne "") "PID=$("$pidAfter".Trim())"

    $logTail = & $adbExe -s $targetDevice logcat -d -t 80 2>$null | Out-String
    $hasFatal = ($logTail -match "FATAL EXCEPTION") -and ($logTail -match "com\.example\.qqqq")
    Report-Check "Android" "No Unhandled Crash During Attack Fuzzing" (-not $hasFatal) ($(if ($hasFatal) { "FATAL EXCEPTION detected" } else { "Clean logcat, no fatal crash" }))
  } else {
    Report-Warn "Android" "App Installation" "com.example.qqqq is not currently installed on $targetDevice (run 'flutter run -d $targetDevice' first)"
  }
} else {
  Report-Warn "Android" "USB Device" "No ADB device found"
}

# ------------------------------------------------------------
# LAYER 5: Static Hardening & Local Storage Encryption Checks
# ------------------------------------------------------------
Write-Host "`n[5/6] Static Manifest, Gradle & Storage Encryption Checks..." -ForegroundColor Yellow
$manifest = Get-Content -Raw "android\app\src\main\AndroidManifest.xml"
Report-Check "Manifest" "Backup Disabled (allowBackup=false)" ($manifest -match 'android:allowBackup="false"') "allowBackup=false"
Report-Check "Manifest" "Cleartext HTTP Blocked (usesCleartextTraffic=false)" ($manifest -match 'android:usesCleartextTraffic="false"') "usesCleartextTraffic=false"

$gradle = Get-Content -Raw "android\app\build.gradle.kts"
Report-Check "Build" "Release R8 Minification Enabled" ($gradle -match 'isMinifyEnabled\s*=\s*true') "isMinifyEnabled=true"

$unencryptedHive = Get-ChildItem -Path lib -Recurse -Filter *.dart |
  Where-Object { $_.FullName -notmatch 'local_storage_service\.dart$' } |
  Select-String -Pattern 'Hive\.openBox'
Report-Check "Storage" "Zero Unencrypted Hive.openBox Calls" ($null -eq $unencryptedHive -or $unencryptedHive.Count -eq 0) ($(if ($unencryptedHive) { "Found unencrypted call" } else { "All boxes encrypted" }))

# ------------------------------------------------------------
# LAYER 6: Local Crypto & App Hardening Suite (flutter test)
# ------------------------------------------------------------
if (-not $SkipFlutterTests) {
  Write-Host "`n[6/6] Offline Crypto, Signature & Rate-Limit Attack Suite..." -ForegroundColor Yellow
  flutter test test/security_attack_simulation_test.dart | Out-Host
  Report-Check "FlutterTest" "Security Attack Simulation Suite" ($LASTEXITCODE -eq 0) "ExitCode=$LASTEXITCODE"
}

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host "AUDIT SUMMARY: $Passed passed/blocked | $Failed failed/exposed | $Warnings warnings" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
if ($Failed -gt 0) { exit 1 }

