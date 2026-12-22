$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error "Không tìm thấy Flutter SDK trong PATH. Hãy cài Flutter cho Windows (https://docs.flutter.dev/get-started/install/windows/desktop) kèm Visual Studio Desktop C++ workload."
    exit 1
}

Write-Host "==> Configuring Windows Desktop & building Release..." -ForegroundColor Cyan
flutter config --enable-windows-desktop
flutter pub get
flutter build windows --release

$ReleaseDir = Join-Path $RootDir "build\windows\x64\runner\Release"
if (-not (Test-Path $ReleaseDir)) {
    Write-Error "Không tìm thấy thư mục Release tại $ReleaseDir"
    exit 1
}

$DistDir = Join-Path $RootDir "dist"
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
$ZipPath = Join-Path $DistDir "AgentCommand-Windows-x64.zip"
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}

Write-Host "==> Packaging portable ZIP: $ZipPath" -ForegroundColor Cyan
Compress-Archive -Path "$ReleaseDir\*" -DestinationPath $ZipPath -Force

Write-Host "==> Done!" -ForegroundColor Green
Write-Host "    Release folder : $ReleaseDir"
Write-Host "    Portable ZIP   : $ZipPath"
