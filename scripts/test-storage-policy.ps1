$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$testDir = Join-Path $repoRoot 'tool/security/storage-rules-test'
if (-not (Test-Path -LiteralPath (Join-Path $testDir 'node_modules/@firebase/rules-unit-testing'))) {
    throw "Storage rule test dependencies are missing. Run 'npm ci --prefix tool/security/storage-rules-test' first."
}
Push-Location -LiteralPath $repoRoot
try {
    if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
        $taskJavaRoot = 'C:\Program Files\Android\Android Studio\jbr'
        if (-not (Test-Path -LiteralPath "$taskJavaRoot\bin\java.exe")) {
            throw 'Java is required for the Storage emulator; no tools were installed or upgraded.'
        }
        $env:JAVA_HOME = $taskJavaRoot
        $env:PATH = "$taskJavaRoot\bin;$env:PATH"
    }
    & firebase emulators:exec --only firestore,storage --project demo-alsheikh-hifz --config firebase.local-test.json "node tool/security/storage-rules-test/storage_policy.test.cjs"
    $taskTestExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $taskTestExitCode
