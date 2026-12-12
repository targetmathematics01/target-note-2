Param(
    [string]$PageOcrPayloadPath = "C:\Program Files\Page OCR\resources\payload"
)
$ErrorActionPreference = "Stop"
if ($null -eq $env:TARGET_NOTE_UPDATE_URL) {
    $env:TARGET_NOTE_UPDATE_URL = 'https://raw.githubusercontent.com/targetmathematics01/target-note-2-downloads/main/update.json'
}
$Root = Split-Path -Parent $PSScriptRoot
Push-Location $Root
try {
    flutter build windows --release "--dart-define=TARGET_NOTE_UPDATE_URL=$env:TARGET_NOTE_UPDATE_URL"
    if ($LASTEXITCODE -ne 0) { throw "Windows build failed" }
    $ReleaseDir = Join-Path $Root "build\windows\x64\runner\Release"
    $DistDir = Join-Path $Root "dist\Target-Note-Windows"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $DistDir) | Out-Null
    if (Test-Path $DistDir) {
        Move-Item -LiteralPath $DistDir -Destination "$DistDir-$(Get-Date -Format yyyyMMddHHmmss)"
    }
    Copy-Item -Recurse $ReleaseDir $DistDir

    if (Test-Path $PageOcrPayloadPath) {
        $RuntimeDest = Join-Path $DistDir "PageOCRRuntime"
        Copy-Item -Recurse $PageOcrPayloadPath $RuntimeDest
        Write-Host "Bundled offline Page OCR runtime into $RuntimeDest"
    }
    if ($env:TARGET_NOTE_CERT_SHA1) {
        $exe = Join-Path $DistDir "target_note_app.exe"
        $params = @("sign","/fd","SHA256","/sha1",$env:TARGET_NOTE_CERT_SHA1)
        if ($env:TARGET_NOTE_TIMESTAMP_URL) {
            $params += @("/tr",$env:TARGET_NOTE_TIMESTAMP_URL,"/td","SHA256")
        }
        & signtool.exe @params $exe
        if ($LASTEXITCODE -ne 0) { throw "Signing failed" }
        & signtool.exe verify /pa $exe
        if ($LASTEXITCODE -ne 0) { throw "Signature verification failed" }
    }
    Write-Host "Built Windows app: $DistDir"
} finally {
    Pop-Location
}
