$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WindowsDir = Split-Path -Parent $ScriptDir
$RepoRoot = Split-Path -Parent $WindowsDir

$DistDir = Join-Path $RepoRoot "dist"
$PublishDir = Join-Path $DistDir "win-x64"
$SnapDir = Join-Path $DistDir "win-snapshots"
$ZipPath = Join-Path $DistDir "PaperPulse-Windows-x64.zip"

Write-Host "==> [1/5] Building PaperPulse.sln (Release)..." -ForegroundColor Cyan
dotnet build (Join-Path $WindowsDir "PaperPulse.sln") -c Release
if ($LASTEXITCODE -ne 0) {
    throw "dotnet build failed with exit code $LASTEXITCODE"
}

Write-Host "==> [2/5] Running PaperPulse.Tests automated core test suite..." -ForegroundColor Cyan
dotnet run --project (Join-Path $WindowsDir "PaperPulse.Tests\PaperPulse.Tests.csproj") -c Release --no-build
if ($LASTEXITCODE -ne 0) {
    throw "PaperPulse.Tests failed with exit code $LASTEXITCODE"
}

Write-Host "==> [3/5] Publishing standalone single-file PaperPulse.exe (win-x64, self-contained)..." -ForegroundColor Cyan
if (Test-Path $PublishDir) { Remove-Item -Recurse -Force $PublishDir }
New-Item -ItemType Directory -Force -Path $PublishDir | Out-Null

dotnet publish (Join-Path $WindowsDir "PaperPulse.Windows\PaperPulse.Windows.csproj") `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=true `
    -p:DebugType=none `
    -p:DebugSymbols=false `
    -o $PublishDir

$ExePath = Join-Path $PublishDir "PaperPulse.exe"
if (-not (Test-Path $ExePath)) {
    throw "Expected single-file executable not found at $ExePath"
}

Write-Host "==> [4/5] Running WPF window mechanics verification & 2x Retina snapshot render..." -ForegroundColor Cyan
$MechOut = Join-Path $DistDir "win-mech-stdout.log"
$MechErr = Join-Path $DistDir "win-mech-stderr.log"
$MechProc = Start-Process -FilePath $ExePath -ArgumentList "--verify-window-mechanics" -Wait -PassThru -NoNewWindow -RedirectStandardOutput $MechOut -RedirectStandardError $MechErr
if (Test-Path $MechOut) { Get-Content $MechOut | Write-Host }
if (Test-Path $MechErr) { Get-Content $MechErr | ForEach-Object { if ($_) { Write-Host $_ -ForegroundColor Red } } }
if ($MechProc.ExitCode -ne 0) {
    throw "Window mechanics verification failed with exit code $($MechProc.ExitCode)"
}

if (Test-Path $SnapDir) { Remove-Item -Recurse -Force $SnapDir }
$SnapOut = Join-Path $DistDir "win-snap-stdout.log"
$SnapErr = Join-Path $DistDir "win-snap-stderr.log"
$SnapProc = Start-Process -FilePath $ExePath -ArgumentList "--render-snapshots=$SnapDir" -Wait -PassThru -NoNewWindow -RedirectStandardOutput $SnapOut -RedirectStandardError $SnapErr
if (Test-Path $SnapOut) { Get-Content $SnapOut | Write-Host }
if (Test-Path $SnapErr) { Get-Content $SnapErr | ForEach-Object { if ($_) { Write-Host $_ -ForegroundColor Red } } }
if ($SnapProc.ExitCode -ne 0) {
    throw "Headless WPF snapshot render failed with exit code $($SnapProc.ExitCode)"
}

$RenderedPngs = Get-ChildItem -Path $SnapDir -Filter "*.png"
if ($RenderedPngs.Count -lt 6) {
    throw "Expected 6 rendered Windows PNG snapshots, found $($RenderedPngs.Count)"
}
foreach ($Png in $RenderedPngs) {
    Write-Host "  Rendered snapshot: $($Png.Name) ($([Math]::Round($Png.Length / 1KB, 1)) KB)" -ForegroundColor Gray
}

Write-Host "==> [5/5] Packaging dist\PaperPulse-Windows-x64.zip..." -ForegroundColor Cyan
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
Compress-Archive -Path "$PublishDir\*" -DestinationPath $ZipPath -Force

$ZipSizeMb = [Math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
Write-Host "SUCCESS: Standalone Windows release packaged at $ZipPath ($ZipSizeMb MB)" -ForegroundColor Green
