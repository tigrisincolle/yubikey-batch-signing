<#
sign-batch.ps1 - Authenticode-sign every unsigned .exe/.dll/.pyd under a folder with a hardware token
(YubiKey, smart card) while entering the PIN once per batch instead of once per file.

  -Path        folder (or one file) to sign
  -Thumbprint  code signing certificate thumbprint (Cert:\CurrentUser\My)
  -Limit N     sign only the first N files (test run). 0 = all
  -BatchSize   files per signtool call (default 25). A YubiKey can drop the session after ~30 signatures
               in one call (SignerSign 0x8010001f). Very large files (hundreds of MB) can also time out;
               re-run with a smaller -BatchSize (e.g. 4). Already-signed files are skipped on re-run.
  -DryRun      list what would be signed, sign nothing
  -TimestampUrl RFC 3161 timestamp server (default http://timestamp.digicert.com)

Files that already carry a VALID signature (Microsoft, Python, ...) are left alone.
The PIN is never stored or passed by this script. Windows asks for it in its own dialog.

Timelimit Inc. - https://tlimit.co.kr - MIT License
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Thumbprint,
    [int]$Limit = 0,
    [int]$BatchSize = 25,
    [switch]$DryRun,
    [string]$TimestampUrl = "http://timestamp.digicert.com"
)
$ErrorActionPreference = "Stop"

# --- certificate -----------------------------------------------------------------------------
$tp = ($Thumbprint -replace '[^0-9A-Fa-f]', '').ToUpper()
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Thumbprint -eq $tp } | Select-Object -First 1
if (-not $cert) { throw "certificate $tp not found. Is the YubiKey plugged in?" }
Write-Host "certificate: $($cert.Subject)  until $($cert.NotAfter.ToString('yyyy-MM-dd'))"

# --- signtool --------------------------------------------------------------------------------
$st = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin" -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\x64\\' } | Sort-Object FullName -Descending | Select-Object -First 1
if (-not $st) { throw "signtool.exe not found (install Windows SDK Signing Tools)" }
Write-Host "signtool:    $($st.FullName)"

# --- collect files ---------------------------------------------------------------------------
Write-Host "scanning $Path ... (this can take a minute)"
$item = Get-Item -LiteralPath $Path
if ($item.PSIsContainer) {
    $all = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -ErrorAction SilentlyContinue |
             Where-Object { $_.Extension -in ".exe", ".dll", ".pyd" })
} else { $all = @($item) }

$todo = New-Object System.Collections.Generic.List[string]
$kept = 0
foreach ($f in $all) {
    $s = Get-AuthenticodeSignature -LiteralPath $f.FullName
    if ($s.Status -eq "Valid") { $kept++ } else { $todo.Add($f.FullName) }
}
if ($Limit -gt 0 -and $todo.Count -gt $Limit) { $todo = $todo.GetRange(0, $Limit) }
Write-Host ("found {0} binaries: {1} already validly signed (left alone), {2} to sign" -f $all.Count, $kept, $todo.Count)
if ($todo.Count -eq 0) { Write-Host "nothing to sign."; exit 0 }
if ($DryRun) { $todo | ForEach-Object { Write-Host "  $_" }; Write-Host "dry run: nothing signed."; exit 0 }

# --- split into as few signtool calls as the command line allows (normally ONE) ----------------
$base = @("sign", "/sha1", $cert.Thumbprint, "/fd", "SHA256", "/tr", $TimestampUrl, "/td", "SHA256")
$maxLen = 30000
$batches = @(); $cur = New-Object System.Collections.Generic.List[string]; $len = 0
foreach ($p in $todo) {
    if ($cur.Count -gt 0 -and ((($len + $p.Length + 3) -gt $maxLen) -or ($cur.Count -ge $BatchSize))) { $batches += ,($cur.ToArray()); $cur.Clear(); $len = 0 }
    $cur.Add($p); $len += $p.Length + 3
}
if ($cur.Count -gt 0) { $batches += ,($cur.ToArray()) }
Write-Host ("signing in {0} signtool call(s). Windows will ask for the YubiKey PIN once per call." -f $batches.Count)
Write-Host "If the PIN window does not appear, check the taskbar (it can open behind this window)."

$n = 0
foreach ($b in $batches) {
    $n++
    Write-Host ("call {0}/{1}: {2} files ..." -f $n, $batches.Count, $b.Count)
    & $st.FullName @base @b
    if ($LASTEXITCODE -ne 0) { Write-Warning "signtool exited with code $LASTEXITCODE (some files may have failed; see check below)" }
}

# --- check -----------------------------------------------------------------------------------
$ok = 0; $bad = @()
foreach ($p in $todo) {
    $s = Get-AuthenticodeSignature -LiteralPath $p
    $ours = $s.SignerCertificate -and $s.SignerCertificate.Thumbprint -eq $cert.Thumbprint
    if ($s.Status -eq "Valid" -and $ours -and $s.TimeStamperCertificate) { $ok++ }
    else { $bad += [pscustomobject]@{ File = $p; Status = $s.Status; Timestamped = [bool]$s.TimeStamperCertificate } }
}
Write-Host ("done: {0} signed and timestamped, {1} problems, {2} left alone" -f $ok, $bad.Count, $kept)
if ($bad.Count) { $bad | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host; exit 1 }
exit 0
