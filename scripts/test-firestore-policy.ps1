param(
  [ValidateSet('strict', 'regression')]
  [string]$Mode = 'strict'
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $repoRoot
try {
  if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    $taskJavaRoot = 'C:\Program Files\Android\Android Studio\jbr'
    if (-not (Test-Path -LiteralPath "$taskJavaRoot\bin\java.exe")) {
      throw 'Java is required for the Firestore emulator; no tools were installed or upgraded.'
    }
    $env:JAVA_HOME = $taskJavaRoot
    $env:PATH = "$taskJavaRoot\bin;$env:PATH"
  }
  & firebase emulators:exec --only firestore --project demo-alsheikh-hifz --config firebase.hifz-test.json "node tool/security/firestore_policy_suite.cjs --mode=$Mode"
  $taskTestExitCode = $LASTEXITCODE
} finally {
  Pop-Location
}
exit $taskTestExitCode
