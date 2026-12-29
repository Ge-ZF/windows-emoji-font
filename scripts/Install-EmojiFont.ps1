#Requires -Version 5.1
<#
.SYNOPSIS
  Install a color emoji font so Windows/Chromium apps render flags and emoji in the
  chosen style (Apple Color Emoji by default, or Noto Color Emoji).

.DESCRIPTION
  Self-elevating, verified, reversible installer. It:
    1. Re-launches itself elevated (UAC) when not running as Administrator.
    2. Uses a previously verified local cache first (offline when present), then
       downloads the font from its upstream GitHub repository. No font binary is
       bundled in this repository. Every candidate is checked against its pinned
       size + SHA-256 (or a newer version recorded by a previous verified -Update).
    3. Copies the font to C:\Windows\Fonts under its own file name (originals untouched).
    4. Points HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts
       "Segoe UI Emoji (TrueType)" at the new file - this is what makes Windows and
       Chromium apps use it for default emoji fallback (input methods, chat apps, etc.).
    5. Registers it for the current session, broadcasts WM_FONTCHANGE, restarts FontCache.
    6. Writes a state/backup folder so -Uninstall or -Status can restore the original.
    7. After a successful install, makes a best-effort online check against GitHub
       (short timeout; never fails offline). If a newer release exists, it downloads
       it, verifies it against the digest GitHub reports, installs it, and refreshes
       the local cache for future offline installs. Use -NoUpdateCheck to skip.

.PARAMETER Style
  apple (default) = Apple Color Emoji (iOS look, macOS 26 build).
  noto            = Google Noto Color Emoji (Windows compatible build).

.PARAMETER Status
  Only report the current state (no changes, no admin needed).

.PARAMETER CheckUpdate
  Ask GitHub whether a newer version than the local/cached font exists.
  Read-only, no admin needed.

.PARAMETER Update
  Download and install the latest release from GitHub (verifies it against the
  digest GitHub reports). Falls back to a versioned file name if the current font
  file is locked by running apps.

.PARAMETER Uninstall
  Restore the original Windows Segoe UI Emoji registration and remove installed replacements.

.PARAMETER NoUpdateCheck
  Skip the post-install online update check (fully offline / no network calls).

.PARAMETER NoCleanup
  Keep downloaded temp files in %TEMP% (for debugging).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1 -Style noto
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1 -Style apple -NoUpdateCheck
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1 -CheckUpdate
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1 -Update
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-EmojiFont.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [ValidateSet('apple', 'noto')]
    [string]$Style = 'apple',
    [switch]$Status,
    [switch]$Uninstall,
    [switch]$CheckUpdate,
    [switch]$Update,
    [switch]$NoUpdateCheck,
    [switch]$NoCleanup
)

$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.ServicePointManager]::SecurityProtocol } catch {}

$RegPath     = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$RegName     = 'Segoe UI Emoji (TrueType)'
$FontsDir    = 'C:\Windows\Fonts'
$StateDir    = Join-Path $env:ProgramData 'EmojiFontInstaller'
$CacheDir    = Join-Path $StateDir 'cache'
$StateFile   = Join-Path $StateDir 'state.json'
$LogFile     = Join-Path $StateDir 'install.log'
$ScriptPath  = $PSCommandPath
$ScriptDir   = Split-Path -Parent $PSCommandPath
$SkillRoot   = Split-Path -Parent $ScriptDir
$VersionsFile = Join-Path $StateDir 'versions.json'

# --- Pinned upstream releases (verified by size + SHA-256, fetched from GitHub) ---
$Catalog = @{
    apple = @{
        DisplayName  = 'Apple Color Emoji (macOS 26 build)'
        Kind         = 'github-release'
        Repo         = 'samuelngs/apple-emoji-ttf'
        Tag          = 'macos-26-20260722-484daf4e'
        FileName     = 'AppleColorEmoji-Windows.ttf'
        InstallName  = 'seguiemjapple.ttf'
        Size         = 256391076
        Sha256       = '18E48F1785564FBF511241E0963B265057BFE742036D8543406C6CE07E48EC0B'
        Url          = 'https://github.com/samuelngs/apple-emoji-ttf/releases/download/macos-26-20260722-484daf4e/AppleColorEmoji-Windows.ttf'
    }
    noto = @{
        DisplayName  = 'Noto Color Emoji (Windows compatible)'
        Kind         = 'github-content'
        Repo         = 'googlefonts/noto-emoji'
        Tag          = 'main'
        ApiUrl       = 'https://api.github.com/repos/googlefonts/noto-emoji/contents/2D/fonts/NotoColorEmoji_WindowsCompatible.ttf?ref=main'
        FileName     = 'NotoColorEmoji_WindowsCompatible.ttf'
        InstallName  = 'NotoColorEmoji.ttf'
        Size         = 10739048
        Sha256       = '2C7EDE2F5438F9C1DA098778BD681535933A345334008BB03FC51119F6B1CD72'
        Url          = 'https://github.com/googlefonts/noto-emoji/raw/main/2D/fonts/NotoColorEmoji_WindowsCompatible.ttf'
    }
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    if (Test-Path -LiteralPath $StateDir) {
        try { Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 } catch {}
    }
    Write-Host $Message
}

function Get-RegValue {
    $p = Get-ItemProperty -Path $RegPath -ErrorAction SilentlyContinue
    if ($null -eq $p) { return $null }
    $prop = $p.PSObject.Properties | Where-Object { $_.Name -eq $RegName }
    if ($null -eq $prop) { return $null }
    return [string]$prop.Value
}

function Get-FileSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Get-GitBlobSha1 {
    # Git blob id = sha1("blob <length>\0" + content); GitHub's contents API reports it.
    param([string]$Path)
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'Read')
    try {
        $sha1 = [System.Security.Cryptography.SHA1]::Create()
        $header = [System.Text.Encoding]::ASCII.GetBytes("blob $($fs.Length)`0")
        [void]$sha1.TransformBlock($header, 0, $header.Length, $null, 0)
        $buffer = New-Object byte[] 1048576
        while (($read = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
            [void]$sha1.TransformBlock($buffer, 0, $read, $null, 0)
        }
        [void]$sha1.TransformFinalBlock((New-Object byte[] 0), 0, 0)
        $hex = ($sha1.Hash | ForEach-Object { $_.ToString('x2') }) -join ''
        $sha1.Dispose()
        return $hex
    } finally { $fs.Close() }
}

function Read-Versions {
    if (-not (Test-Path -LiteralPath $VersionsFile)) { return $null }
    try { return (Get-Content -LiteralPath $VersionsFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Test-KnownFont {
    # Accept the pinned upstream release, or a newer release previously recorded by a
    # verified -Update in versions.json (under the installer state directory).
    param([string]$Path, [hashtable]$Def, [string]$StyleKey)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $f = Get-Item -LiteralPath $Path -Force
    if ($f.Length -eq [int64]$Def.Size) {
        if ((Get-FileSha256 -Path $Path) -eq $Def.Sha256) { return $true }
    }
    $v = Read-Versions
    if ($v) {
        $prop = $v.PSObject.Properties | Where-Object { $_.Name -eq $StyleKey } | Select-Object -First 1
        if ($prop -and $prop.Value -and $prop.Value.sha256 -and $prop.Value.size) {
            if ($f.Length -eq [int64]$prop.Value.size -and (Get-FileSha256 -Path $Path) -eq ([string]$prop.Value.sha256).ToUpper()) { return $true }
        }
    }
    return $false
}

function Get-ActiveFontPath {
    # The font the skill considers current: the registered replacement if active,
    # otherwise the verified cached copy. Never the Windows original.
    param([hashtable]$Def)
    $base = [IO.Path]::GetFileNameWithoutExtension($Def.InstallName)
    $current = Get-RegValue
    $candidates = @()
    if ($current) { $candidates += (Join-Path $FontsDir $current) }
    $candidates += (Join-Path $CacheDir $Def.FileName)
    $candidates += (Join-Path $FontsDir $Def.InstallName)
    foreach ($p in $candidates) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $leaf = Split-Path -Leaf $p
        if ($leaf -eq 'seguiemj.ttf') { continue }
        if ($leaf -eq $Def.FileName -or $leaf -eq $Def.InstallName -or $leaf -like ($base + '*.ttf')) { return $p }
    }
    return $null
}

function Get-RemoteLatest {
    # Best-effort online lookup. Returns $null when offline / rate-limited / error.
    param([hashtable]$Def)
    $headers = @{ 'User-Agent' = 'windows-emoji-font-skill'; 'Accept' = 'application/vnd.github+json' }
    $old = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        if ($Def.Kind -eq 'github-release') {
            $relUri = "https://api.github.com/repos/$($Def.Repo)/releases/latest"
            $r = Invoke-RestMethod -Uri $relUri -Headers $headers -TimeoutSec 12
            $a = $r.assets | Where-Object { $_.name -eq $Def.FileName } | Select-Object -First 1
            if (-not $a) { return $null }
            $sha = $null
            if ($a.digest -and ([string]$a.digest) -match '^sha256:([0-9a-fA-F]{64})$') { $sha = $Matches[1].ToUpper() }
            return @{ Version = [string]$r.tag_name; Size = [int64]$a.size; Url = [string]$a.browser_download_url; Sha256 = $sha; GitBlob = $null }
        }
        elseif ($Def.Kind -eq 'github-content') {
            $c = Invoke-RestMethod -Uri $Def.ApiUrl -Headers $headers -TimeoutSec 12
            $sha7 = ([string]$c.sha)
            if ($sha7.Length -gt 7) { $sha7 = $sha7.Substring(0, 7) }
            return @{ Version = ('main@' + $sha7); Size = [int64]$c.size; Url = $Def.Url; Sha256 = $null; GitBlob = [string]$c.sha }
        }
    } catch { return $null } finally { $ProgressPreference = $old }
    return $null
}

function Get-UpdateState {
    # State: offline | no-local | latest | newer
    param([string]$StyleKey, [hashtable]$Def)
    $remote = Get-RemoteLatest -Def $Def
    if (-not $remote) { return @{ State = 'offline'; Remote = $null; Local = $null } }
    $local = Get-ActiveFontPath -Def $Def
    if (-not $local) { return @{ State = 'no-local'; Remote = $remote; Local = $null } }
    $same = $false
    if ($Def.Kind -eq 'github-content') {
        if ($remote.GitBlob) { $same = ((Get-GitBlobSha1 -Path $local) -eq $remote.GitBlob.ToLower()) }
    } else {
        if ($remote.Sha256) { $same = ((Get-FileSha256 -Path $local) -eq $remote.Sha256) }
        else { $same = ($remote.Version -eq $Def.Tag) }
    }
    $state = if ($same) { 'latest' } else { 'newer' }
    return @{ State = $state; Remote = $remote; Local = $local }
}

function Show-Status {
    $current = Get-RegValue
    Write-Host '== Windows emoji font status =='
    Write-Host ("Registry '{0}' = '{1}'" -f $RegName, $current)
    foreach ($key in @('apple', 'noto')) {
        $d = $Catalog[$key]
        $p = Join-Path $FontsDir $d.InstallName
        $installedOk = Test-KnownFont -Path $p -Def $d -StyleKey $key
        $b = Join-Path $CacheDir $d.FileName
        $cacheOk = Test-KnownFont -Path $b -Def $d -StyleKey $key
        Write-Host ("  {0,-6} {1}" -f $key, $d.DisplayName)
        Write-Host ("         system file {0}: {1}" -f $d.InstallName, $installedOk)
        Write-Host ("         cached copy {0}: {1}" -f $d.FileName, $cacheOk)
    }
    $orig = Join-Path $FontsDir 'seguiemj.ttf'
    Write-Host ("  original Windows 'seguiemj.ttf' untouched: {0}" -f (Test-Path -LiteralPath $orig))
    if (-not $current) { Write-Host '  >>> Not installed (no registration value found).' }
    elseif ($current -eq 'seguiemj.ttf') { Write-Host '  >>> Default Windows emoji font is active (flags show as letters).' }
    else {
        $match = $Catalog.Values | Where-Object { $_.InstallName -eq $current -or $current -like ([IO.Path]::GetFileNameWithoutExtension($_.InstallName) + '*.ttf') } | Select-Object -First 1
        if ($match) { Write-Host ("  >>> Active style: {0} ({1}). Restart apps (fully quit + reopen) or reboot to load it." -f $match.DisplayName, $current) }
        else { Write-Host ("  >>> Active file: {0} (not in catalog)." -f $current) }
    }
    $v = Read-Versions
    if ($v) {
        foreach ($key in @('apple', 'noto')) {
            $prop = $v.PSObject.Properties | Where-Object { $_.Name -eq $key } | Select-Object -First 1
            if ($prop -and $prop.Value -and $prop.Value.version) { Write-Host ("  Last verified {0} update: {1} (sha256 {2}...)" -f $key, $prop.Value.version, ([string]$prop.Value.sha256).Substring(0, 12)) }
        }
    }
    if (Test-Path -LiteralPath $StateFile) {
        try {
            $st = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
            Write-Host ("  State: installed style '{0}' at {1}" -f $st.style, $st.installedAt)
            if ($st.version) { Write-Host ("  Installed version: {0}" -f $st.version) }
            if ($st.originalValue) { Write-Host ("  Original registry value saved: '{0}'" -f $st.originalValue) }
        } catch {}
    }
}

function Show-UpdateStatus {
    $def = $Catalog[$Style]
    Write-Host ("== Online update check: {0} ==" -f $def.DisplayName)
    $us = Get-UpdateState -StyleKey $Style -Def $def
    switch ($us.State) {
        'offline'   { Write-Host '  GitHub is unreachable (offline or rate-limited). A previously verified cached font would still allow installation.' }
        'no-local'  { Write-Host ("  Latest online: {0}. No local/cached copy found to compare." -f $us.Remote.Version) }
        'latest'    { Write-Host ("  Up to date: local font matches the latest online version ({0})." -f $us.Remote.Version) }
        'newer'     { Write-Host ("  NEWER VERSION AVAILABLE: online {0}  (local: {1})" -f $us.Remote.Version, (Split-Path -Leaf $us.Local))
                      Write-Host '  Run with -Update (or re-run the install) to download, verify and install it.' }
    }
}

function Invoke-Download {
    param([string]$Url, [string]$Destination)
    $dir = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
    # Prefer curl.exe: follows redirects, retries, works behind GitHub's CDN.
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $errOut = Join-Path $dir 'curl-error.txt'
        $outLog = Join-Path $dir 'curl-out.txt'
        foreach ($f in @($errOut, $outLog)) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
        $curlArgs = @('-sSL', '--fail', '--retry', '5', '--retry-delay', '3', '--retry-all-errors', '--connect-timeout', '30',
                      '--max-time', '1800', '-A', 'Mozilla/5.0', '-o', "`"$Destination`"", "`"$Url`"")
        # Run curl as a separate process so progress/retry text on stderr cannot be
        # mistaken for a terminating error by $ErrorActionPreference = 'Stop'.
        $proc = Start-Process -FilePath $curl.Source -ArgumentList $curlArgs -NoNewWindow -PassThru -Wait `
            -RedirectStandardError $errOut -RedirectStandardOutput $outLog
        if (Test-Path -LiteralPath $errOut) {
            $errText = (Get-Content -LiteralPath $errOut -Raw -ErrorAction SilentlyContinue)
            if ($errText) { $t = ($errText -replace '\s+', ' ').Trim(); Write-Log ("  curl stderr: " + $t.Substring(0, [Math]::Min(240, $t.Length))) }
            Remove-Item -LiteralPath $errOut -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $outLog -Force -ErrorAction SilentlyContinue
        if ($proc.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $Destination)) {
            throw "curl failed with exit code $($proc.ExitCode) for $Url"
        }
        return
    }
    Write-Log '  curl.exe not found; falling back to Invoke-WebRequest.'
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -TimeoutSec 1800 -ErrorAction Stop
}

function Install-FontFile {
    # Copy $SourcePath into Windows\Fonts, verifying the copy. Returns the full path of the
    # installed file. If the default file name is locked by a running process, falls back
    # to a versioned file name (base-<tag>.ttf) so an update can still take effect.
    param([hashtable]$Def, [string]$SourcePath, [string]$ExpectedSha, [string]$Tag)
    $srcHash = Get-FileSha256 -Path $SourcePath
    $default = Join-Path $FontsDir $Def.InstallName
    if ((Test-Path -LiteralPath $default) -and ((Get-FileSha256 -Path $default) -eq $srcHash)) {
        return $default
    }
    $names = @($Def.InstallName)
    if ($Tag) {
        $safe = ($Tag -replace '[^A-Za-z0-9._-]', '-')
        $base = [IO.Path]::GetFileNameWithoutExtension($Def.InstallName)
        $names += ($base + '-' + $safe + '.ttf')
    }
    $lastErr = $null
    foreach ($n in $names) {
        $dst = Join-Path $FontsDir $n
        try {
            Copy-Item -LiteralPath $SourcePath -Destination $dst -Force -ErrorAction Stop
            $h = Get-FileSha256 -Path $dst
            if ($h -eq $ExpectedSha) { return $dst }
            $lastErr = "hash mismatch after copy to $dst"
        } catch { $lastErr = $_.Exception.Message }
    }
    throw "Could not install the font file into $FontsDir (locked by running apps?). Fully quit browsers/apps or reboot, then retry. Last error: $lastErr"
}

function Set-ActiveFont {
    # Point the system emoji family at $DstPath, register it, broadcast, refresh cache.
    param([string]$DstPath)
    $leaf = Split-Path -Leaf $DstPath
    Set-ItemProperty -Path $RegPath -Name $RegName -Value $leaf
    $now = Get-RegValue
    Write-Log ("Registry updated: '{0}' = '{1}'" -f $RegName, $now)
    if ($now -ne $leaf) { throw "Registry value did not stick (got '$now')." }
    try {
        Add-Type -Namespace EmojiFontNative -Name Gdi -MemberDefinition @'
[DllImport("gdi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
public static extern int AddFontResourceEx(string lpszFilename, uint fl, System.IntPtr pdv);
[DllImport("user32.dll", CharSet=CharSet.Auto)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, uint Msg, System.UIntPtr wParam, System.IntPtr lParam, uint fuFlags, uint uTimeout, out System.UIntPtr lpdwResult);
'@
        $added = [EmojiFontNative.Gdi]::AddFontResourceEx($DstPath, 0, [IntPtr]::Zero)
        $r = [UIntPtr]::Zero
        [void][EmojiFontNative.Gdi]::SendMessageTimeout([IntPtr]0xffff, 0x001D, [UIntPtr]::Zero, [IntPtr]::Zero, 2, 3000, [ref]$r)
        Write-Log "AddFontResourceEx=$added ; WM_FONTCHANGE broadcast sent"
    } catch { Write-Log "Font broadcast warning: $($_.Exception.Message)" }
    try { Restart-Service -Name FontCache -Force -ErrorAction Stop; Write-Log 'FontCache restarted.' } catch { Write-Log "FontCache restart warning: $($_.Exception.Message)" }
}

function Write-StateFile {
    param([string]$StyleKey, [hashtable]$Def, [string]$DstPath, [string]$Sha, [string]$Version, [string]$Original, [string]$Source)
    $state = [ordered]@{
        style         = $StyleKey
        displayName   = $Def.DisplayName
        installName   = (Split-Path -Leaf $DstPath)
        sha256        = $Sha
        version       = $Version
        originalValue = $Original
        installedAt   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        source        = $Source
        sourceUrl     = $Def.Url
    }
    ($state | ConvertTo-Json) | Set-Content -LiteralPath $StateFile -Encoding UTF8
}

function Save-CachedCopy {
    # Persist a verified font into the local cache + versions.json so later installs on
    # this machine (even offline) use the newer verified font too.
    param([string]$StyleKey, [hashtable]$Def, [string]$SourcePath, [string]$Sha, [int64]$Size, [string]$Version)
    try {
        $cached = Join-Path $CacheDir $Def.FileName
        if (-not (Test-Path -LiteralPath $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }
        Copy-Item -LiteralPath $SourcePath -Destination $cached -Force -ErrorAction Stop
        $v = Read-Versions
        if (-not $v) { $v = New-Object psobject }
        $entry = [pscustomobject]@{ version = $Version; sha256 = $Sha; size = $Size; updatedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
        $newObj = [ordered]@{}
        foreach ($k in @('apple', 'noto')) {
            if ($k -eq $StyleKey) { $newObj[$k] = $entry; continue }
            $prop = $v.PSObject.Properties | Where-Object { $_.Name -eq $k } | Select-Object -First 1
            if ($prop -and $prop.Value) { $newObj[$k] = $prop.Value }
        }
        ($newObj | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $VersionsFile -Encoding UTF8
        Write-Log "Cached copy refreshed: $cached"
    } catch { Write-Log "Cache refresh warning: $($_.Exception.Message)" }
}

function Remove-OldReplacements {
    param([hashtable]$Def, [string]$ActiveLeaf)
    $orig = 'seguiemj.ttf'
    $base = [IO.Path]::GetFileNameWithoutExtension($Def.InstallName)
    $files = @()
    foreach ($d in $Catalog.Values) {
        $files += (Join-Path $FontsDir $d.InstallName)
        $b = [IO.Path]::GetFileNameWithoutExtension($d.InstallName)
        $files += (Get-ChildItem -LiteralPath $FontsDir -Filter ($b + '*.ttf') -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    $files = $files | Select-Object -Unique
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        $leaf = Split-Path -Leaf $f
        if ($leaf -eq $orig -or $leaf -eq $ActiveLeaf) { continue }
        try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop; Write-Log "Removed unused replacement font: $leaf" }
        catch { Write-Log "Old replacement font still in use (safe to delete after reboot): $leaf" }
    }
}

function Invoke-ApplyUpdate {
    # Download the latest from GitHub, verify against GitHub's digest, install, persist.
    param([string]$StyleKey)
    $def = $Catalog[$StyleKey]
    $remote = Get-RemoteLatest -Def $def
    if (-not $remote) { return @{ Ok = $false; Updated = $false; Msg = 'GitHub is unreachable (offline or rate-limited).' } }
    $local = Get-ActiveFontPath -Def $def
    $current = Get-RegValue
    if ($local) {
        $same = $false
        if ($def.Kind -eq 'github-content') {
            if ($remote.GitBlob) { $same = ((Get-GitBlobSha1 -Path $local) -eq $remote.GitBlob.ToLower()) }
        } elseif ($remote.Sha256) {
            $same = ((Get-FileSha256 -Path $local) -eq $remote.Sha256)
        } else { $same = ($remote.Version -eq $def.Tag) }
        if ($same) {
            # Already current on disk; make sure it is the registered active font.
            if ($current -ne $def.InstallName -and $current -ne (Split-Path -Leaf $local)) {
                # active file may be the old name; only report when nothing else to do
            }
            return @{ Ok = $true; Updated = $false; Msg = ("Already on the latest version ({0})." -f $remote.Version) }
        }
    }
    if ($def.Kind -eq 'github-release' -and -not $remote.Sha256) {
        return @{ Ok = $false; Updated = $false; Msg = ("Newer release {0} found, but GitHub did not report a sha256 digest to verify it; skipped." -f $remote.Version) }
    }
    Write-Log ("Downloading latest {0} ({1})..." -f $def.DisplayName, $remote.Version)
    $tmp = Join-Path $env:TEMP ('emoji-update-' + $def.FileName)
    Invoke-Download -Url $remote.Url -Destination $tmp
    $got = Get-Item -LiteralPath $tmp
    $hash = Get-FileSha256 -Path $tmp
    if ($def.Kind -eq 'github-release') {
        if ($got.Length -ne $remote.Size -or $hash -ne $remote.Sha256) { throw "Update download failed verification (size=$($got.Length) sha256=$hash)" }
    } else {
        if ($got.Length -ne $remote.Size) { throw "Update download failed verification (size=$($got.Length))" }
        if ((Get-GitBlobSha1 -Path $tmp) -ne $remote.GitBlob.ToLower()) { throw 'Update download failed verification (blob sha)' }
    }
    Write-Log ("Downloaded and verified: {0} bytes, sha256 {1}" -f $got.Length, $hash)
    $dst = Install-FontFile -Def $def -SourcePath $tmp -ExpectedSha $hash -Tag $remote.Version
    Write-Log ("Installed font file: {0} ({1} bytes, hash OK)" -f $dst, $got.Length)
    Set-ActiveFont -DstPath $dst
    $orig = 'seguiemj.ttf'
    $bf = Join-Path $StateDir 'registry-original.txt'
    if (Test-Path -LiteralPath $bf) { $saved = (Get-Content -LiteralPath $bf -Raw -Encoding UTF8).Trim(); if ($saved -and $saved -ne 'seguiemj.ttf' -and (Test-Path -LiteralPath (Join-Path $FontsDir $saved))) { $orig = $saved } }
    Write-StateFile -StyleKey $StyleKey -Def $def -DstPath $dst -Sha $hash -Version $remote.Version -Original $orig -Source 'update'
    Save-CachedCopy -StyleKey $StyleKey -Def $def -SourcePath $tmp -Sha $hash -Size $got.Length -Version $remote.Version
    Remove-OldReplacements -Def $def -ActiveLeaf (Split-Path -Leaf $dst)
    if (-not $NoCleanup) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    return @{ Ok = $true; Updated = $true; Msg = ("Updated to {0}. Restart apps or reboot to load it." -f $remote.Version); Version = $remote.Version }
}

# ============================ MAIN ============================
if ($Status) { Show-Status; exit 0 }
if ($CheckUpdate) { Show-UpdateStatus; exit 0 }

if (-not (Test-Admin)) {
    Write-Host 'Requesting administrator privileges (UAC)...'
    $logBefore = 0
    if (Test-Path -LiteralPath $LogFile) { $logBefore = (Get-Item -LiteralPath $LogFile -Force).Length }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"")
    if ($Uninstall) { $argList += '-Uninstall' }
    elseif ($Update) { $argList += @('-Update', '-Style', $Style) }
    else { $argList += @('-Style', $Style) }
    if ($NoUpdateCheck) { $argList += '-NoUpdateCheck' }
    if ($NoCleanup) { $argList += '-NoCleanup' }
    try {
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -PassThru -ErrorAction Stop
        $p.WaitForExit()
    } catch {
        Write-Host "Elevation was cancelled or failed: $($_.Exception.Message)"
        Write-Host 'Nothing was changed. You can also right-click the font file and choose "Install for all users".'
        exit 1
    }
    # Show what the elevated run wrote to the log.
    if (Test-Path -LiteralPath $LogFile) {
        try {
            $fs = [System.IO.File]::Open($LogFile, 'Open', 'Read', 'ReadWrite')
            try {
                if ($logBefore -gt $fs.Length) { $logBefore = 0 }
                [void]$fs.Seek($logBefore, 'Begin')
                $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                $newText = $sr.ReadToEnd()
            } finally { $fs.Close() }
            if ($newText.Trim()) { Write-Host $newText.Trim() }
        } catch {}
    }
    Show-Status
    exit 0
}

if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }

try {
    # ---------------- UNINSTALL ----------------
    if ($Uninstall) {
        Write-Log '=== Uninstall: restoring original Segoe UI Emoji registration ==='
        $original = 'seguiemj.ttf'
        $backupFile = Join-Path $StateDir 'registry-original.txt'
        if (Test-Path -LiteralPath $backupFile) {
            $saved = (Get-Content -LiteralPath $backupFile -Raw -Encoding UTF8).Trim()
            $isReplacement = $false
            foreach ($d in $Catalog.Values) { if ($d.InstallName -eq $saved -or $saved -like ([IO.Path]::GetFileNameWithoutExtension($d.InstallName) + '*.ttf')) { $isReplacement = $true } }
            if ($saved -and -not $isReplacement) { $original = $saved }
        }
        Set-ItemProperty -Path $RegPath -Name $RegName -Value $original -ErrorAction Stop
        Write-Log ("Registry restored: '{0}' = '{1}'" -f $RegName, $original)
        foreach ($d in $Catalog.Values) {
            $base = [IO.Path]::GetFileNameWithoutExtension($d.InstallName)
            $files = @(Get-ChildItem -LiteralPath $FontsDir -Filter ($base + '*.ttf') -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
            foreach ($f in $files) {
                $leaf = Split-Path -Leaf $f
                if ($leaf -eq $original) { continue }
                try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop; Write-Log "Removed replacement font: $leaf" }
                catch { Write-Log "Could not remove $leaf (in use; delete after reboot): $($_.Exception.Message)" }
            }
        }
        try { Restart-Service -Name FontCache -Force -ErrorAction Stop; Write-Log 'FontCache restarted.' } catch { Write-Log "FontCache restart warning: $($_.Exception.Message)" }
        if (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $backupFile) { Remove-Item -LiteralPath $backupFile -Force -ErrorAction SilentlyContinue }
        Write-Log 'RESULT=SUCCESS (uninstalled). Restart apps or reboot to load the original font.'
        exit 0
    }

    # ---------------- UPDATE ONLY ----------------
    if ($Update) {
        Write-Log ("=== Update emoji font: {0} ===" -f $Catalog[$Style].DisplayName)
        $r = Invoke-ApplyUpdate -StyleKey $Style
        Write-Log ("Update result: {0}" -f $r.Msg)
        if (-not $r.Ok) { Write-Log 'RESULT=FAILED (update). Existing installation was left as is.'; exit 1 }
        Write-Log 'RESULT=SUCCESS (update).'
        exit 0
    }

    # ---------------- INSTALL ----------------
    $def = $Catalog[$Style]
    Write-Log ("=== Install emoji font: {0} ===" -f $def.DisplayName)

    # 1) Pick a verified font source: local cache -> upstream GitHub download.
    $cached = Join-Path $CacheDir $def.FileName
    $tmp = Join-Path $env:TEMP $def.FileName
    $sourcePath = $null
    $sourceKind = $null
    if (Test-KnownFont -Path $cached -Def $def -StyleKey $Style) {
        $sourcePath = $cached; $sourceKind = 'cache'
        Write-Log "Using verified cached font: $cached"
    } else {
        Write-Log "Cached font missing or invalid; downloading from: $($def.Url)"
        try { Invoke-Download -Url $def.Url -Destination $tmp } catch { throw "Download failed: $($_.Exception.Message). This skill does not bundle the font; check the network and the upstream URL, or place a verified copy at $cached and re-run." }
        if (-not (Test-Path -LiteralPath $tmp)) { throw 'Download produced no file.' }
        $got = (Get-Item -LiteralPath $tmp).Length
        $hash = Get-FileSha256 -Path $tmp
        Write-Log ("Downloaded {0} bytes, sha256 {1}" -f $got, $hash)
        if ($got -ne [int64]$def.Size -or $hash -ne $def.Sha256) { throw "Verification failed: the downloaded file does not match the pinned release (size=$got hash=$hash)." }
        $sourcePath = $tmp; $sourceKind = 'download'
        try {
            if (-not (Test-Path -LiteralPath $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }
            Copy-Item -LiteralPath $tmp -Destination $cached -Force
        } catch { Write-Log "Cache copy warning: $($_.Exception.Message)" }
    }

    $srcHash = Get-FileSha256 -Path $sourcePath
    $srcSize = (Get-Item -LiteralPath $sourcePath -Force).Length
    $srcVersion = $def.Tag
    if ($sourceKind -eq 'cache') {
        # If this machine already refreshed the cached copy from a verified -Update, record that version.
        $v = Read-Versions
        if ($v) {
            $prop = $v.PSObject.Properties | Where-Object { $_.Name -eq $Style } | Select-Object -First 1
            if ($prop -and $prop.Value -and $prop.Value.sha256 -and ([string]$prop.Value.sha256).ToUpper() -eq $srcHash -and $prop.Value.version) { $srcVersion = [string]$prop.Value.version }
        }
    }

    # 2) Remember the genuine original registry value (never one of our own replacement files).
    $backupFile = Join-Path $StateDir 'registry-original.txt'
    $current = Get-RegValue
    Write-Log ("Current registry value: '{0}' = '{1}'" -f $RegName, $current)
    $isReplacement = $false
    foreach ($d in $Catalog.Values) { if ($d.InstallName -eq $current -or $current -like ([IO.Path]::GetFileNameWithoutExtension($d.InstallName) + '*.ttf')) { $isReplacement = $true } }
    $originalValue = if ($current -and -not $isReplacement) { $current } else { 'seguiemj.ttf' }
    Set-Content -LiteralPath $backupFile -Value $originalValue -Encoding UTF8 -NoNewline
    Write-Log "Saved original registry value: '$originalValue'"

    # 3) Copy the font into Windows\Fonts (never overwrites seguiemj.ttf) and redirect the system emoji family.
    $dst = Install-FontFile -Def $def -SourcePath $sourcePath -ExpectedSha $srcHash -Tag $srcVersion
    Write-Log ("Installed font file: {0} ({1} bytes, hash OK)" -f $dst, $srcSize)
    Set-ActiveFont -DstPath $dst
    Write-StateFile -StyleKey $Style -Def $def -DstPath $dst -Sha $srcHash -Version $srcVersion -Original $originalValue -Source $sourceKind
    Remove-OldReplacements -Def $def -ActiveLeaf (Split-Path -Leaf $dst)
    if (-not $NoCleanup -and (Test-Path -LiteralPath $tmp) -and ($tmp -ne $cached)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

    Write-Log ("RESULT=SUCCESS (installed from {0})." -f $sourceKind)
    Write-Host ("Installed: {0} -> {1}" -f $def.DisplayName, $dst)
    Write-Host 'Fully quit and reopen browsers/chat apps (Tabbit, Chrome, Edge, DeepSeek Harness, WeChat...) or reboot.'

    # 4) Post-install: best-effort online check; install a genuinely newer release when found.
    if (-not $NoUpdateCheck) {
        Write-Log 'Checking online for a newer version (offline-safe)...'
        $us = Get-UpdateState -StyleKey $Style -Def $def
        if ($us.State -eq 'offline') {
            Write-Log 'Online check skipped: GitHub unreachable (offline). The font was installed successfully.'
        } elseif ($us.State -eq 'latest') {
            Write-Log ("Online check: installed version is the latest ({0}). No update needed." -f $us.Remote.Version)
        } elseif ($us.State -eq 'newer') {
            Write-Log ("Online check: newer version {0} found; updating..." -f $us.Remote.Version)
            try {
                $r = Invoke-ApplyUpdate -StyleKey $Style
                if ($r.Ok) { Write-Log ("Update: {0}" -f $r.Msg) } else { Write-Log ("Update skipped: {0}" -f $r.Msg) }
            } catch { Write-Log ("Update failed (already installed version stays): {0}" -f $_.Exception.Message) }
        }
    } else {
        Write-Log 'Online update check skipped (-NoUpdateCheck).'
    }
    exit 0
} catch {
    Write-Log ("RESULT=FAILED: {0}" -f $_.Exception.Message)
    exit 1
}
