# MIT License - Authenticode-sign assemblium.exe via Certum SimplySign (Win32 user32.dll) + Microsoft signtool.exe
param(
    [string]$BinaryPath = "",
    [string]$Version = "v0.11.0",
    [string]$OutDir = "dist",
    [string]$CertConfigPath = (Join-Path $PSScriptRoot "certificate.txt"),
    [switch]$DryRunSelfSigned,
    [switch]$Locate
)

$ErrorActionPreference = "Stop"

# --- Secret Hygiene FIRST (before Add-Type or Start-Process!) ---
# Capture secrets into local variables, immediately scrub process environment, and mask in Actions logs.
$script:SignLogin = $env:WINDOWS_SIGNING_LOGIN
$script:SignOtpSecret = $env:WINDOWS_SIGNING_OTP_SECRET
[Environment]::SetEnvironmentVariable("WINDOWS_SIGNING_LOGIN", $null, "Process")
[Environment]::SetEnvironmentVariable("WINDOWS_SIGNING_OTP_SECRET", $null, "Process")
if (-not [string]::IsNullOrWhiteSpace($script:SignLogin)) {
    Write-Host "::add-mask::$($script:SignLogin)"
}
if (-not [string]::IsNullOrWhiteSpace($script:SignOtpSecret)) {
    Write-Host "::add-mask::$($script:SignOtpSecret)"
}

. (Join-Path $PSScriptRoot "totp.ps1")

$MaxBinaryBytes = 1048576  # Strictly < 1.00 MB INCLUDING Authenticode signature

function Find-SimplySignExe {
    $candidates = @(
        "C:\Program Files\Certum\SimplySign Desktop\SimplySignDesktop.exe",
        "C:\Program Files (x86)\Certum\SimplySign Desktop\SimplySignDesktop.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $found = Get-ChildItem -Path "C:\Program Files", "C:\Program Files (x86)" -Filter "SimplySignDesktop.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.FullName }
    throw "Could not locate SimplySignDesktop.exe after installation"
}

function Initialize-Win32SignHelper {
    if ("Assemblium.Win32Sign" -as [type]) { return }
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace Assemblium {
    public class CtrlInfo {
        public IntPtr Hwnd;
        public string ClassName;
        public string Text;
        public int Style;
        public bool Visible;
        public int Left, Top, Right, Bottom;
        public bool IsEdit {
            get {
                return ClassName.Equals("Edit", StringComparison.OrdinalIgnoreCase) ||
                       ClassName.IndexOf(".EDIT.", StringComparison.OrdinalIgnoreCase) >= 0;
            }
        }
        public bool IsButton {
            get {
                return ClassName.Equals("Button", StringComparison.OrdinalIgnoreCase) ||
                       ClassName.IndexOf(".BUTTON.", StringComparison.OrdinalIgnoreCase) >= 0;
            }
        }
        public bool IsPasswordEdit {
            get { return IsEdit && ((Style & 0x0020) != 0); } // ES_PASSWORD = 0x20
        }
    }

    public static class Win32Sign {
        private const int GWL_STYLE = -16;
        private const uint WM_SETTEXT = 0x000C;
        private const uint WM_GETTEXT = 0x000D;
        private const uint BM_CLICK = 0x00F5;
        private const uint SMTO_ABORTIFHUNG = 0x0002;

        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT { public int Left, Top, Right, Bottom; }

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassNameW(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

        [DllImport("user32.dll")]
        private static extern int GetWindowLongW(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll")]
        private static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessageTimeoutW(
            IntPtr hWnd, uint Msg, IntPtr wParam, string lParam,
            uint fuFlags, uint uTimeout, out IntPtr lpdwResult);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessageTimeoutW(
            IntPtr hWnd, uint Msg, IntPtr wParam, StringBuilder lParam,
            uint fuFlags, uint uTimeout, out IntPtr lpdwResult);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessageTimeoutW(
            IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam,
            uint fuFlags, uint uTimeout, out IntPtr lpdwResult);

        public static string GetClass(IntPtr hWnd) {
            var sb = new StringBuilder(256);
            GetClassNameW(hWnd, sb, 256);
            return sb.ToString();
        }

        public static string GetNonSecretText(IntPtr hWnd) {
            var sb = new StringBuilder(256);
            IntPtr res;
            SendMessageTimeoutW(hWnd, WM_GETTEXT, (IntPtr)256, sb, SMTO_ABORTIFHUNG, 2000, out res);
            return sb.ToString();
        }

        public static bool SetText(IntPtr hWnd, string text) {
            IntPtr res;
            IntPtr ok = SendMessageTimeoutW(hWnd, WM_SETTEXT, IntPtr.Zero, text, SMTO_ABORTIFHUNG, 5000, out res);
            return ok != IntPtr.Zero;
        }

        public static bool ClickButton(IntPtr hWnd) {
            IntPtr res;
            IntPtr ok = SendMessageTimeoutW(hWnd, BM_CLICK, IntPtr.Zero, IntPtr.Zero, SMTO_ABORTIFHUNG, 5000, out res);
            return ok != IntPtr.Zero;
        }

        public static List<IntPtr> FindVisibleTopWindows(int targetPid) {
            var list = new List<IntPtr>();
            EnumWindows((hWnd, lParam) => {
                uint pid = 0;
                GetWindowThreadProcessId(hWnd, out pid);
                if ((int)pid == targetPid && IsWindowVisible(hWnd)) {
                    list.Add(hWnd);
                }
                return true;
            }, IntPtr.Zero);
            return list;
        }

        public static List<CtrlInfo> EnumVisibleChildren(IntPtr parentHwnd) {
            var list = new List<CtrlInfo>();
            EnumChildWindows(parentHwnd, (hWnd, lParam) => {
                if (!IsWindowVisible(hWnd)) return true;
                string cname = GetClass(hWnd);
                RECT rc;
                GetWindowRect(hWnd, out rc);
                int style = GetWindowLongW(hWnd, GWL_STYLE);
                var info = new CtrlInfo {
                    Hwnd = hWnd,
                    ClassName = cname,
                    Style = style,
                    Visible = true,
                    Left = rc.Left, Top = rc.Top, Right = rc.Right, Bottom = rc.Bottom,
                    Text = ""
                };
                // Never read EDIT control text (may hold credentials)
                if (!info.IsEdit) {
                    info.Text = GetNonSecretText(hWnd);
                }
                list.Add(info);
                return true;
            }, IntPtr.Zero);
            return list;
        }
    }
}
"@
}

function Open-SimplySignLoginDialog {
    Initialize-Win32SignHelper

    # Stop any pre-existing instance so we own $daemon cleanly
    Get-Process -Name "SimplySignDesktop*" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1

    $exe = Find-SimplySignExe
    Write-Host "[sign] 1/2 Starting SimplySign Desktop tray daemon: $exe"
    $daemon = Start-Process -FilePath $exe -PassThru

    # First launch initializes the notification-area daemon with no visible window; wait ~10s verifying it stays alive
    for ($s = 1; $s -le 10; $s++) {
        Start-Sleep -Seconds 1
        if ($daemon.HasExited) {
            throw "SimplySign Desktop daemon (PID $($daemon.Id)) exited unexpectedly during startup (exit code $($daemon.ExitCode))"
        }
    }
    Write-Host "[sign] 2/2 Signaling SimplySign Desktop daemon (PID $($daemon.Id)) via second launch to show Sign-In window..."
    $null = Start-Process -FilePath $exe

    # Poll visible top-level windows owned by $daemon.Id until the Sign-In dialog with 2 visible EDITs + Ok button appears
    $deadline = (Get-Date).AddSeconds(35)
    while ((Get-Date) -lt $deadline) {
        if ($daemon.HasExited) {
            throw "SimplySign Desktop daemon exited while waiting for Sign-In dialog (exit code $($daemon.ExitCode))"
        }
        $topWins = [Assemblium.Win32Sign]::FindVisibleTopWindows($daemon.Id)
        foreach ($hwnd in $topWins) {
            $children = [Assemblium.Win32Sign]::EnumVisibleChildren($hwnd)
            $edits = @($children | Where-Object { $_.IsEdit } | Sort-Object Top, Left)
            $buttons = @($children | Where-Object { $_.IsButton })
            $okBtn = $buttons | Where-Object { $_.Text.Replace("&", "").Trim() -match "^(?i)(ok|sign\s*in|log\s*in|zaloguj)$" } | Select-Object -First 1
            $cancelBtn = $buttons | Where-Object { $_.Text.Replace("&", "").Trim() -match "^(?i)(cancel|anuluj)$" } | Select-Object -First 1
            if ($edits.Count -ge 2 -and $okBtn) {
                $winTitle = [Assemblium.Win32Sign]::GetNonSecretText($hwnd)
                $winClass = [Assemblium.Win32Sign]::GetClass($hwnd)
                Write-Host "[sign] Located Sign-In dialog: pid=$($daemon.Id) class='$winClass' title='$winTitle'"
                Write-Host "[sign]   Login EDIT : class='$($edits[0].ClassName)' rect=($($edits[0].Left),$($edits[0].Top)-$($edits[0].Right),$($edits[0].Bottom)) password=$($edits[0].IsPasswordEdit)"
                Write-Host "[sign]   OTP   EDIT : class='$($edits[1].ClassName)' rect=($($edits[1].Left),$($edits[1].Top)-$($edits[1].Right),$($edits[1].Bottom)) password=$($edits[1].IsPasswordEdit)"
                Write-Host "[sign]   OK  BUTTON : class='$($okBtn.ClassName)' label='$($okBtn.Text.Trim())' rect=($($okBtn.Left),$($okBtn.Top)-$($okBtn.Right),$($okBtn.Bottom))"
                if ($cancelBtn) {
                    Write-Host "[sign]   Cancel BTN : class='$($cancelBtn.ClassName)' label='$($cancelBtn.Text.Trim())'"
                }
                return @{
                    Daemon    = $daemon
                    Hwnd      = $hwnd
                    LoginEdit = $edits[0]
                    OtpEdit   = $edits[1]
                    OkButton  = $okBtn
                    CancelBtn = $cancelBtn
                }
            }
        }
        Start-Sleep -Milliseconds 500
    }

    # Diagnostic summary (non-secret metadata only)
    $diagWins = [Assemblium.Win32Sign]::FindVisibleTopWindows($daemon.Id)
    Write-Host "[sign] Diagnostic: visible top-level windows for PID $($daemon.Id): $($diagWins.Count)"
    foreach ($hw in $diagWins) {
        $t = [Assemblium.Win32Sign]::GetNonSecretText($hw)
        $c = [Assemblium.Win32Sign]::GetClass($hw)
        $ch = [Assemblium.Win32Sign]::EnumVisibleChildren($hw)
        Write-Host "[sign]   Window class='$c' title='$t' visibleChildren=$($ch.Count)"
        foreach ($item in $ch) {
            Write-Host "[sign]     child class='$($item.ClassName)' isEdit=$($item.IsEdit) isBtn=$($item.IsButton) top=$($item.Top) text='$($item.Text)'"
        }
    }
    throw "SimplySign Desktop Sign-In dialog with 2 visible EDIT controls and OK button did not appear within 35s"
}

function Invoke-SignTool {
    param(
        [Parameter(Mandatory)][string]$SignTool,
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$Sha1,
        [string]$TimestampUrl = ""
    )
    $args = @("sign", "/fd", "SHA256", "/sha1", $Sha1, "/d", "Assemblium Web Browser", "/du", "https://github.com/abedelez/assemblium")
    if ($TimestampUrl) {
        $args += @("/tr", $TimestampUrl, "/td", "SHA256")
    }
    $args += $FilePath

    $maxAttempts = 3
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        Write-Host "[sign] Running signtool.exe (attempt $attempt/$maxAttempts)..."
        & $SignTool @args
        if ($LASTEXITCODE -eq 0) { return }
        if ($attempt -eq $maxAttempts) {
            throw "signtool.exe sign failed after $maxAttempts attempts (exit code $LASTEXITCODE)"
        }
        Start-Sleep -Seconds (3 * $attempt)
    }
}

# --- Mode 1: -Locate smoke mode (launches SimplySign twice, locates controls via Win32, clicks Cancel) ---
if ($Locate) {
    $dlg = Open-SimplySignLoginDialog
    if (-not $dlg.CancelBtn) {
        throw "SimplySign Sign-In dialog located, but Cancel button was not found"
    }
    Write-Host "[sign] -Locate mode: clicking Cancel button via WM BM_CLICK..."
    $clicked = [Assemblium.Win32Sign]::ClickButton($dlg.CancelBtn.Hwnd)
    if (-not $clicked) {
        throw "SendMessageTimeoutW(BM_CLICK) failed on Cancel button"
    }
    Write-Host "[sign] -Locate smoke check PASSED."
    exit 0
}

if ([string]::IsNullOrWhiteSpace($BinaryPath)) {
    throw "-BinaryPath is required unless -Locate is specified"
}
$resolvedBin = (Resolve-Path -LiteralPath $BinaryPath).Path
$signTool = Find-SignToolExe
Write-Host "[sign] Using signtool: $signTool"

# --- Mode 2: -DryRunSelfSigned (zero-secret CI check of signtool + < 1 MB size gate) ---
if ($DryRunSelfSigned) {
    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("assemblium-sign-dryrun-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
    $testExe = Join-Path $tmpDir "assemblium.exe"
    Copy-Item -LiteralPath $resolvedBin -Destination $testExe -Force
    $tempCert = $null
    try {
        $tempCert = New-SelfSignedCertificate `
            -Type CodeSigningCert `
            -Subject "CN=Assemblium CI DryRun Test" `
            -CertStoreLocation "Cert:\CurrentUser\My" `
            -NotAfter (Get-Date).AddHours(1)
        Invoke-SignTool -SignTool $signTool -FilePath $testExe -Sha1 $tempCert.Thumbprint
        $sig = Get-AuthenticodeSignature -FilePath $testExe
        if (-not $sig.SignerCertificate -or $sig.SignerCertificate.Thumbprint -ne $tempCert.Thumbprint) {
            throw "Dry-run signature thumbprint mismatch"
        }
        $signedSize = (Get-Item -LiteralPath $testExe).Length
        Write-Host "[sign] Dry-run signed PE size: $signedSize bytes ($([math]::Round($signedSize / 1024, 1)) KB)"
        if ($signedSize -ge $MaxBinaryBytes) {
            throw "Dry-run signed assemblium.exe exceeds 1.00 MB ceiling ($signedSize B)"
        }
        Write-Host "[sign] Dry-run Authenticode signing & < 1.00 MB size check PASSED (status=$($sig.Status), signer=$($sig.SignerCertificate.Subject))."
    } finally {
        if ($tempCert) {
            Remove-Item -LiteralPath ("Cert:\CurrentUser\My\" + $tempCert.Thumbprint) -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    exit 0
}

# --- Mode 3: Real Certum SimplySign tag-release signing ---
if ([string]::IsNullOrWhiteSpace($script:SignLogin) -or [string]::IsNullOrWhiteSpace($script:SignOtpSecret)) {
    throw "WINDOWS_SIGNING_LOGIN and WINDOWS_SIGNING_OTP_SECRET must be set in environment"
}

$cfg = Read-PinnedKeyValues -Path $CertConfigPath
foreach ($k in @("sha1", "sha256", "subject", "issuer", "timestamp")) {
    if (-not $cfg.ContainsKey($k) -or [string]::IsNullOrWhiteSpace($cfg[$k])) {
        throw "Missing required key '$k' in $CertConfigPath"
    }
}
$expectedSha1 = $cfg["sha1"].ToUpperInvariant()
$expectedSha256 = $cfg["sha256"].ToUpperInvariant()
$expectedSubject = $cfg["subject"]
$expectedIssuer = $cfg["issuer"]
$timestampUrl = $cfg["timestamp"]

$dlg = Open-SimplySignLoginDialog

# Single clean sign-in submission (never spam retries)
$otp = Get-FreshTotpCodeFromBase32 -Base32Secret $script:SignOtpSecret -MinRemainingSeconds 8
Write-Host "::add-mask::$otp"

Write-Host "[sign] Filling Login & OTP EDIT controls via WM_SETTEXT and clicking OK via BM_CLICK..."
if (-not [Assemblium.Win32Sign]::SetText($dlg.LoginEdit.Hwnd, $script:SignLogin)) {
    throw "WM_SETTEXT failed on Login EDIT control"
}
if (-not [Assemblium.Win32Sign]::SetText($dlg.OtpEdit.Hwnd, $otp)) {
    throw "WM_SETTEXT failed on OTP EDIT control"
}
Start-Sleep -Milliseconds 200
if (-not [Assemblium.Win32Sign]::ClickButton($dlg.OkButton.Hwnd)) {
    throw "BM_CLICK failed on OK button"
}

# Clear local credential copies immediately after submitting
$script:SignLogin = $null
$script:SignOtpSecret = $null
$otp = $null

# Poll Cert:\CurrentUser\My up to 60s for the pinned Certum cloud certificate
Write-Host "[sign] Waiting for pinned certificate ($expectedSha1) in Cert:\CurrentUser\My..."
$cert = $null
$certDeadline = (Get-Date).AddSeconds(60)
while ((Get-Date) -lt $certDeadline) {
    $cert = Get-ChildItem -Path "Cert:\CurrentUser\My" -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $expectedSha1 } |
        Select-Object -First 1
    if ($cert) { break }
    Start-Sleep -Seconds 1
}
if (-not $cert) {
    $cnt = (Get-ChildItem -Path "Cert:\CurrentUser\My" -ErrorAction SilentlyContinue | Measure-Object).Count
    throw "Timed out waiting 60s for certificate $expectedSha1 in Cert:\CurrentUser\My (found $cnt certs)"
}
$actualCertSha256 = $cert.GetCertHashString([System.Security.Cryptography.HashAlgorithmName]::SHA256).ToUpperInvariant()
if ($actualCertSha256 -ne $expectedSha256) {
    throw "Loaded certificate SHA-256 mismatch! Expected=$expectedSha256 Actual=$actualCertSha256"
}
Write-Host "[sign] Pinned Certum certificate verified in store (SHA-256 matched)."

Invoke-SignTool -SignTool $signTool -FilePath $resolvedBin -Sha1 $expectedSha1 -TimestampUrl $timestampUrl

# Verify signature with Microsoft signtool AND PowerShell Get-AuthenticodeSignature
& $signTool verify /pa /v $resolvedBin
if ($LASTEXITCODE -ne 0) {
    throw "signtool verify /pa failed with exit code $LASTEXITCODE"
}

$sig = Get-AuthenticodeSignature -FilePath $resolvedBin
if ($sig.Status -ne "Valid") {
    throw "Authenticode signature status is not Valid: $($sig.Status) ($($sig.StatusMessage))"
}
if ($sig.SignerCertificate.Thumbprint.ToUpperInvariant() -ne $expectedSha1) {
    throw "Signer thumbprint mismatch: $($sig.SignerCertificate.Thumbprint)"
}
if ($sig.SignerCertificate.Subject -ne $expectedSubject) {
    throw "Signer subject mismatch: Expected='$expectedSubject' Actual='$($sig.SignerCertificate.Subject)'"
}
if ($sig.SignerCertificate.Issuer -ne $expectedIssuer) {
    throw "Signer issuer mismatch: Expected='$expectedIssuer' Actual='$($sig.SignerCertificate.Issuer)'"
}
if (-not $sig.TimeStamperCertificate) {
    throw "Missing RFC 3161 timestamp countersignature on $resolvedBin"
}

# Enforce strictly < 1.00 MB AFTER Authenticode signing!
$signedSize = (Get-Item -LiteralPath $resolvedBin).Length
Write-Host "[sign] Signed assemblium.exe size: $signedSize bytes ($([math]::Round($signedSize / 1024, 1)) KB)"
if ($signedSize -ge $MaxBinaryBytes) {
    throw "Signed assemblium.exe exceeds 1.00 MB ceiling ($signedSize B >= $MaxBinaryBytes B)"
}
Write-Host "[sign] Authenticode Valid: $($sig.SignerCertificate.Subject) | TSA: $($sig.TimeStamperCertificate.Subject)"

# Package signed release archive & Unix-LF SHA256SUMS.windows
$stageDir = Join-Path $OutDir "assemblium-$Version-windows-x86_64"
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
Copy-Item -LiteralPath $resolvedBin -Destination (Join-Path $stageDir "assemblium.exe") -Force
foreach ($doc in @("LICENSE", "README.md", "BENCHMARKS.md")) {
    if (Test-Path -LiteralPath $doc) {
        Copy-Item -LiteralPath $doc -Destination $stageDir -Force
    }
}
$zipPath = Join-Path $OutDir "assemblium-$Version-windows-x86_64.zip"
Compress-Archive -Path $stageDir -DestinationPath $zipPath -Force
$zipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
$sumPath = Join-Path $OutDir "SHA256SUMS.windows"
[System.IO.File]::WriteAllText($sumPath, "$zipHash  assemblium-$Version-windows-x86_64.zip`n", [System.Text.Encoding]::ASCII)
Write-Host "[sign] Packaged signed archive: $zipPath ($zipHash)"
