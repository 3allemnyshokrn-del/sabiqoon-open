param(
  [string]$DeviceId
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$projectId = 'demo-alsheikh-hifz'
$emulatorPorts = @(19099, 18081, 15001, 19199)
$portsToCheck = @($emulatorPorts + @(4400, 4500, 9150))

if (-not (Get-Command firebase -ErrorAction SilentlyContinue)) {
  throw 'Firebase CLI is required. Install it before starting the local test app.'
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  throw 'Flutter is required. Add Flutter to PATH before starting the local test app.'
}

$adbCommand = Get-Command adb.exe -ErrorAction SilentlyContinue
$adbPath = if ($null -ne $adbCommand) { $adbCommand.Source } else { $null }
if ($null -eq $adbPath) {
  $sdkRoot = $null
  $localPropertiesPath = Join-Path $repoRoot 'android/local.properties'
  if (Test-Path -LiteralPath $localPropertiesPath) {
    $sdkLine = Get-Content -LiteralPath $localPropertiesPath |
      Where-Object { $_ -match '^sdk\.dir=' } |
      Select-Object -First 1
    if ($null -ne $sdkLine) {
      $sdkRoot = ($sdkLine -replace '^sdk\.dir=', '').Replace('\\', '\')
    }
  }

  $adbCandidates = @(
    if ($sdkRoot) { Join-Path $sdkRoot 'platform-tools/adb.exe' }
    if ($env:ANDROID_SDK_ROOT) { Join-Path $env:ANDROID_SDK_ROOT 'platform-tools/adb.exe' }
    if ($env:ANDROID_HOME) { Join-Path $env:ANDROID_HOME 'platform-tools/adb.exe' }
    if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Android/sdk/platform-tools/adb.exe' }
  ) | Select-Object -Unique

  $adbPath = $adbCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}
if (-not $adbPath) {
  throw 'Android Debug Bridge (adb) was not found. Install Android SDK Platform-Tools or set ANDROID_SDK_ROOT.'
}

$javaCommand = Get-Command java -ErrorAction SilentlyContinue
$taskJavaRoot = $null
if ($null -eq $javaCommand) {
  foreach ($javaCandidate in @(
    'C:\Program Files\Android\Android Studio\jbr\bin\java.exe',
    'C:\Program Files\Microsoft\jdk-21.0.7.6-hotspot\bin\java.exe'
  )) {
    if (Test-Path -LiteralPath $javaCandidate) {
      $taskJavaRoot = Split-Path -Parent (Split-Path -Parent $javaCandidate)
      break
    }
  }
  if ($null -eq $taskJavaRoot) {
    throw 'Java 21 or newer is required for the Firebase emulators.'
  }
}

$taskNode22 = $null
foreach ($taskNodeCandidate in (where.exe node 2>$null)) {
  if ((& $taskNodeCandidate --version 2>$null) -match '^v22\.') {
    $taskNode22 = Split-Path -Parent $taskNodeCandidate
    break
  }
}

# adb prints its first-start notice on stderr. Under 'Stop' that notice would end
# the script, so only this adb call runs with 'Continue'.
$adbErrorPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$deviceOutput = @(& $adbPath devices -l 2>&1)
$ErrorActionPreference = $adbErrorPreference
if ($LASTEXITCODE -ne 0) {
  throw "ADB could not enumerate devices: $($deviceOutput -join ' ')"
}
$connectedDeviceIds = @(
  $deviceOutput |
    Where-Object { $_ -match '^\S.*\s+device(?:\s|$)' } |
    ForEach-Object {
      [regex]::Match($_, '^(?<serial>.+?)\s+device(?:\s|$)').Groups['serial'].Value
    }
)
if ($DeviceId) {
  if ($connectedDeviceIds -notcontains $DeviceId) {
    throw "Device '$DeviceId' is not connected to ADB. Pair it over Wi-Fi, then run adb devices -l."
  }
} elseif ($connectedDeviceIds.Count -eq 1) {
  $DeviceId = $connectedDeviceIds[0]
} elseif ($connectedDeviceIds.Count -eq 0) {
  throw 'No Android device is paired. Enable Wireless debugging, run adb pair <IP>:<pairing-port>, then retry.'
} else {
  throw "Several Android devices are connected: $($connectedDeviceIds -join ', '). Pass one with -DeviceId."
}

foreach ($port in $portsToCheck) {
  $listener = $null
  try {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
    $listener.Start()
  } catch {
    throw "Port $port is already in use. Stop the process using that port, then retry."
  } finally {
    if ($null -ne $listener) {
      $listener.Stop()
    }
  }
}

$forwardedPorts = [System.Collections.Generic.List[int]]::new()
Push-Location -LiteralPath $repoRoot
$previousPath = $env:PATH
$previousJavaHome = $env:JAVA_HOME
$previousAuthEmulatorHost = $env:FIREBASE_AUTH_EMULATOR_HOST
$previousFirestoreEmulatorHost = $env:FIRESTORE_EMULATOR_HOST
$previousProjectId = $env:GCLOUD_PROJECT
$previousXdgConfigHome = $env:XDG_CONFIG_HOME
$previousFunctionsDiscoveryTimeout = $env:FUNCTIONS_DISCOVERY_TIMEOUT
try {
  if ($null -ne $taskJavaRoot) {
    $env:JAVA_HOME = $taskJavaRoot
    $env:PATH = "$taskJavaRoot\bin;$env:PATH"
  }
  if ($null -ne $taskNode22) {
    $env:PATH = "$taskNode22;$env:PATH"
  } else {
    Write-Warning 'Node.js 22 was not found. The Functions emulator may use another Node version.'
  }
  $env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:19099'
  $env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:18081'
  $env:GCLOUD_PROJECT = $projectId
  $env:FUNCTIONS_DISCOVERY_TIMEOUT = '60'
  $taskFirebaseConfigHome = Join-Path $env:TEMP "sabiqoon-android-firebase-cli-$PID"
  New-Item -ItemType Directory -Path $taskFirebaseConfigHome -Force | Out-Null
  $env:XDG_CONFIG_HOME = $taskFirebaseConfigHome

  foreach ($port in $emulatorPorts) {
    $adbErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $reverseOutput = @(& $adbPath -s $DeviceId reverse "tcp:$port" "tcp:$port" 2>&1)
    $ErrorActionPreference = $adbErrorPreference
    if ($LASTEXITCODE -ne 0) {
      throw "Could not route emulator port $port to device '$DeviceId': $($reverseOutput -join ' ')"
    }
    $forwardedPorts.Add($port)
  }

  Write-Host "Starting local Android app for '$DeviceId' against Firebase demo project '$projectId'."
  Write-Host 'Local emulator requests are routed through ADB reverse; no production Firebase services are used.'
  $command = "node functions/seed_local_test_users.cjs && flutter run --debug -d `"$DeviceId`" --no-pub --dart-define=SABIQOON_LOCAL_FIREBASE_EMULATORS=true --dart-define=SABIQOON_RELEASE=local-android-emulator"
  & firebase emulators:exec --only auth,firestore,functions,storage --project $projectId --config firebase.local-test.json $command
  if ($LASTEXITCODE -ne 0) {
    throw "The emulator-backed Android run exited with code $LASTEXITCODE."
  }
} finally {
  foreach ($port in $forwardedPorts) {
    try {
      & $adbPath -s $DeviceId reverse --remove "tcp:$port" 2>$null | Out-Null
    } catch {
      # Best effort: the phone may already be unplugged, and cleanup must still finish.
    }
  }
  $env:PATH = $previousPath
  $env:JAVA_HOME = $previousJavaHome
  $env:FIREBASE_AUTH_EMULATOR_HOST = $previousAuthEmulatorHost
  $env:FIRESTORE_EMULATOR_HOST = $previousFirestoreEmulatorHost
  $env:GCLOUD_PROJECT = $previousProjectId
  $env:XDG_CONFIG_HOME = $previousXdgConfigHome
  $env:FUNCTIONS_DISCOVERY_TIMEOUT = $previousFunctionsDiscoveryTimeout
  Pop-Location
}
