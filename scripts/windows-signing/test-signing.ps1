# MIT License - Zero-secret CI verification of Windows PE metadata, TOTP (bare Base32 & otpauth://), pinned configs, and dry-run signing
param(
    [Parameter(Mandatory)][string]$BinaryPath,
    [string]$ExpectedVersion = "0.11.0.0"
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "totp.ps1")

Write-Host "=== 1. Verifying RFC 6238 TOTP Test Vectors (Bare Base32 & otpauth:// URI) ==="
# Official RFC 6238 Appendix B SHA-1 test secret ("12345678901234567890")
$rfcSecretAscii = [System.Text.Encoding]::ASCII.GetBytes("12345678901234567890")
$rfcSecretB32 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
$decoded = ConvertFrom-Base32String -Encoded $rfcSecretB32
if ([Convert]::ToBase64String($decoded) -ne [Convert]::ToBase64String($rfcSecretAscii)) {
    throw "Base32 decode mismatch against RFC 6238 test secret"
}
$vectors = @(
    @{ t = 59L;          d8 = "94287082"; d6 = "287082" },
    @{ t = 1111111109L;  d8 = "07081804"; d6 = "081804" },
    @{ t = 1111111111L;  d8 = "14050471"; d6 = "050471" },
    @{ t = 1234567890L;  d8 = "89005924"; d6 = "005924" },
    @{ t = 2000000000L;  d8 = "69279037"; d6 = "279037" }
)
foreach ($v in $vectors) {
    $got8 = Get-TotpCode -KeyBytes $decoded -UnixTime $v.t -StepSeconds 30 -Digits 8
    $got6 = Get-TotpCode -KeyBytes $decoded -UnixTime $v.t -StepSeconds 30 -Digits 6
    if ($got8 -ne $v.d8 -or $got6 -ne $v.d6) {
        throw "TOTP vector mismatch at t=$($v.t): expected $($v.d8)/$($v.d6), got $got8/$got6"
    }
}

# Verify bare Base32 parsing
$pBare = Parse-TotpSecret -RawSecret $rfcSecretB32
if ($pBare.Secret -ne $rfcSecretB32 -or $pBare.Digits -ne 6 -or $pBare.Period -ne 30 -or $pBare.Algorithm -ne "SHA1") {
    throw "Bare Base32 Parse-TotpSecret mismatch"
}

# Verify full otpauth://totp/... URI parsing & RFC 6238 output
$otpUri = "otpauth://totp/Certum:user%40example.com?secret=$rfcSecretB32&issuer=Certum&algorithm=SHA1&digits=6&period=30"
$pUri = Parse-TotpSecret -RawSecret $otpUri
if ($pUri.Secret -ne $rfcSecretB32 -or $pUri.Digits -ne 6 -or $pUri.Period -ne 30 -or $pUri.Algorithm -ne "SHA1") {
    throw "otpauth:// URI Parse-TotpSecret mismatch: $($pUri | ConvertTo-Json -Compress)"
}
$uriKey = ConvertFrom-Base32String -Encoded $pUri.Secret
$uriGot6 = Get-TotpCode -KeyBytes $uriKey -UnixTime 59L -StepSeconds $pUri.Period -Digits $pUri.Digits -Algorithm $pUri.Algorithm
if ($uriGot6 -ne "287082") {
    throw "otpauth:// TOTP computation mismatch: expected 287082, got $uriGot6"
}
Write-Host "  [PASS] All 5 RFC 6238 SHA-1 TOTP vectors + bare Base32 & otpauth:// URI parsing verified."

Write-Host "=== 2. Verifying Pinned SimplySign & Certificate Metadata Files ==="
$ss = Read-PinnedKeyValues -Path (Join-Path $PSScriptRoot "simplysign.txt")
if ($ss["sha256"] -notmatch "^[0-9a-f]{64}$") { throw "Invalid simplysign.txt sha256" }
if ($ss["product"] -notmatch "^\{[0-9A-F\-]{36}\}$") { throw "Invalid simplysign.txt product GUID" }
if ($ss["url"] -notmatch "^https://files\.certum\.eu/") { throw "Invalid simplysign.txt URL" }

$certCfg = Read-PinnedKeyValues -Path (Join-Path $PSScriptRoot "certificate.txt")
if ($certCfg["sha1"] -notmatch "^[0-9A-F]{40}$") { throw "Invalid certificate.txt sha1" }
if ($certCfg["sha256"] -notmatch "^[0-9A-F]{64}$") { throw "Invalid certificate.txt sha256" }
if ($certCfg["subject"] -notmatch "CN=Abdallah Abu-Elezz") { throw "Invalid certificate.txt subject" }
if ($certCfg["issuer"] -notmatch "CN=Certum Code Signing 2021 CA") { throw "Invalid certificate.txt issuer" }
Write-Host "  [PASS] simplysign.txt and certificate.txt schema & hashes valid."

Write-Host "=== 3. Verifying Windows PE VERSIONINFO & asInvoker Manifest ==="
$vi = (Get-Item -LiteralPath $BinaryPath).VersionInfo
Write-Host "  CompanyName     : $($vi.CompanyName)"
Write-Host "  FileDescription : $($vi.FileDescription)"
Write-Host "  ProductName     : $($vi.ProductName)"
Write-Host "  OriginalFilename: $($vi.OriginalFilename)"
Write-Host "  FileVersion     : $($vi.FileVersion)"
Write-Host "  LegalCopyright  : $($vi.LegalCopyright)"
if ($vi.CompanyName -ne "Abdallah Abu-Elezz") { throw "CompanyName mismatch: '$($vi.CompanyName)'" }
if ($vi.FileDescription -ne "Assemblium Web Browser") { throw "FileDescription mismatch: '$($vi.FileDescription)'" }
if ($vi.ProductName -ne "Assemblium") { throw "ProductName mismatch: '$($vi.ProductName)'" }
if ($vi.OriginalFilename -ne "assemblium.exe") { throw "OriginalFilename mismatch: '$($vi.OriginalFilename)'" }
if ($vi.FileVersion -ne $ExpectedVersion) { throw "FileVersion mismatch: '$($vi.FileVersion)'" }
if ($vi.LegalCopyright -ne "MIT License") { throw "LegalCopyright mismatch: '$($vi.LegalCopyright)'" }

$rawBytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $BinaryPath).Path)
$rawText = [System.Text.Encoding]::ASCII.GetString($rawBytes)
if ($rawText -notmatch 'level="asInvoker"') {
    throw "Embedded UAC asInvoker manifest not found in PE .rsrc"
}
Write-Host "  [PASS] Windows PE VERSIONINFO and UAC asInvoker manifest verified."

Write-Host "=== 4. Running Zero-Secret Authenticode Dry-Run via signtool.exe ==="
& (Join-Path $PSScriptRoot "sign-windows.ps1") -BinaryPath $BinaryPath -DryRunSelfSigned
if ($LASTEXITCODE -ne 0) {
    throw "sign-windows.ps1 -DryRunSelfSigned failed"
}
Write-Host "=== ALL WINDOWS PE METADATA & SIGNING CHECKS PASSED ==="
