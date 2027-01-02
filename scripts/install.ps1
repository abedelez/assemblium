# Assemblium v0.11.0 Windows x86-64 Installer
# Usage: irm https://raw.githubusercontent.com/abedelez/assemblium/main/scripts/install.ps1 | iex

$ErrorActionPreference = "Stop"

$Version = "v0.11.0"
$Repo = if ($env:ASSEMBLIUM_REPO) { $env:ASSEMBLIUM_REPO } else { "abedelez/assemblium" }
$Archive = "assemblium-$Version-windows-x86_64.zip"
$BaseUrl = "https://github.com/$Repo/releases/download/$Version"
$InstallDir = Join-Path $env:LOCALAPPDATA "Assemblium"
$TempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("assemblium-install-" + [System.Guid]::NewGuid().ToString("N"))

Write-Host "Installing Assemblium $Version (Windows x86-64, pure NASM assembly)..." -ForegroundColor Cyan

New-Item -ItemType Directory -Force -Path $TempDir | Out-Null
try {
    $ZipPath = Join-Path $TempDir $Archive
    $SumsPath = Join-Path $TempDir "SHA256SUMS"

    Write-Host "  Downloading $Archive..."
    Invoke-WebRequest -Uri "$BaseUrl/$Archive" -OutFile $ZipPath -UseBasicParsing

    Write-Host "  Downloading SHA256SUMS..."
    Invoke-WebRequest -Uri "$BaseUrl/SHA256SUMS" -OutFile $SumsPath -UseBasicParsing

    # Verify SHA-256 checksum
    $ExpectedLine = Get-Content $SumsPath | Where-Object { $_ -match [regex]::Escape($Archive) } | Select-Object -First 1
    if (-not $ExpectedLine) {
        throw "SHA256SUMS does not contain an entry for $Archive"
    }
    $ExpectedHash = ($ExpectedLine -split "\s+")[0].ToLowerInvariant()
    $ActualHash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()

    if ($ActualHash -ne $ExpectedHash) {
        throw "SHA-256 checksum mismatch! Expected: $ExpectedHash, Actual: $ActualHash"
    }
    Write-Host "  SHA-256 verified: $ActualHash" -ForegroundColor Green

    # Extract and install binary
    $ExtractDir = Join-Path $TempDir "extract"
    Expand-Archive -Path $ZipPath -DestinationPath $ExtractDir -Force

    $ExeFile = Get-ChildItem -Path $ExtractDir -Recurse -Filter "assemblium.exe" | Select-Object -First 1
    if (-not $ExeFile) {
        throw "assemblium.exe not found inside $Archive"
    }

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    $DestExe = Join-Path $InstallDir "assemblium.exe"
    Copy-Item -Path $ExeFile.FullName -Destination $DestExe -Force

    # Print Authenticode signature status/signer cleanly (non-blocking)
    try {
        $sig = Get-AuthenticodeSignature -FilePath $DestExe
        if ($sig.Status -eq "Valid" -and $sig.SignerCertificate) {
            Write-Host "  Authenticode verified: $($sig.SignerCertificate.Subject)" -ForegroundColor Green
        } elseif ($sig.SignerCertificate) {
            Write-Host "  Authenticode status: $($sig.Status) ($($sig.SignerCertificate.Subject))" -ForegroundColor Yellow
        } else {
            Write-Host "  Authenticode status: $($sig.Status)" -ForegroundColor Yellow
        }
    } catch {
        Write-Host "  Authenticode check skipped: $_" -ForegroundColor Yellow
    }

    # Add $InstallDir to current user's PATH if not already present
    $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if (-not $UserPath) { $UserPath = "" }
    $PathParts = $UserPath -split ";" | Where-Object { $_ -ne "" }
    if ($PathParts -notcontains $InstallDir) {
        $NewPath = if ($UserPath) { "$UserPath;$InstallDir" } else { $InstallDir }
        [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
        $env:Path = "$env:Path;$InstallDir"
        Write-Host "  Added $InstallDir to user PATH." -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "Assemblium $Version installed to $DestExe" -ForegroundColor Green
    & $DestExe --version
} finally {
    if (Test-Path $TempDir) {
        Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
