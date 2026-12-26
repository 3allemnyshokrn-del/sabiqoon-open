$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$projectId = 'demo-alsheikh-hifz'
$taskPortsToCheck = @(19099, 18081, 15001, 19199, 58529, 4400, 4500, 9150)

if (-not (Get-Command firebase -ErrorAction SilentlyContinue)) {
  throw 'Firebase CLI is required. Install it before starting the local test app.'
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  throw 'Flutter is required. Add Flutter to PATH before starting the local test app.'
}
$taskJavaRoot = $null
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
  $taskJavaRoot = 'C:\Program Files\Android\Android Studio\jbr'
  if (-not (Test-Path -LiteralPath "$taskJavaRoot\bin\java.exe")) {
    throw 'Java is required for the Firebase emulators. Install Java 21 or newer or add it to PATH.'
  }
}
$taskNode22 = $null
foreach ($taskNodeCandidate in (where.exe node)) {
  if ((& $taskNodeCandidate --version 2>$null) -match '^v22\.') {
    $taskNode22 = Split-Path -Parent $taskNodeCandidate
    break
  }
}
foreach ($port in $taskPortsToCheck) {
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
  $taskFirebaseConfigHome = Join-Path $env:TEMP "sabiqoon-firebase-cli-$PID"
  New-Item -ItemType Directory -Path $taskFirebaseConfigHome -Force | Out-Null
  $env:XDG_CONFIG_HOME = $taskFirebaseConfigHome
  # Debug mode is required: the web Auth plugin reads the emulator origin preset
  # in lib/core/utils/firebase_emulator_origin_web.dart only in debug builds.
  # A debug build is served as static files: flutter run's debug web devices
  # wait for a Dart debugger connection before the app starts.
  $command = 'node functions/seed_local_test_users.cjs && flutter build web --debug --no-pub --dart-define=SABIQOON_LOCAL_FIREBASE_EMULATORS=true --dart-define=SABIQOON_RELEASE=local-emulator && python -m http.server 58529 --bind localhost --directory build/web'
  & firebase emulators:exec --only auth,firestore,functions,storage --project $projectId --config firebase.local-test.json $command
  if ($LASTEXITCODE -ne 0) {
    throw "The emulator-backed Flutter run exited with code $LASTEXITCODE."
  }
} finally {
  $env:PATH = $previousPath
  $env:JAVA_HOME = $previousJavaHome
  $env:FIREBASE_AUTH_EMULATOR_HOST = $previousAuthEmulatorHost
  $env:FIRESTORE_EMULATOR_HOST = $previousFirestoreEmulatorHost
  $env:GCLOUD_PROJECT = $previousProjectId
  $env:XDG_CONFIG_HOME = $previousXdgConfigHome
  $env:FUNCTIONS_DISCOVERY_TIMEOUT = $previousFunctionsDiscoveryTimeout
  Pop-Location
}
