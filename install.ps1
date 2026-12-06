# Semantic Guess installer bootstrap. ASCII-only so it parses identically under
# any Windows codepage, with or without BOM, via `irm | iex` or `powershell -File`.
# Usage:
#   irm https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install.ps1 | iex
# The real installer (Chinese messages) is fetched as UTF-8 bytes and decoded
# explicitly, so mirrors that omit charset headers cannot corrupt it.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$__url = 'https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install-core.ps1'

function __FetchUtf8([string]$u, [string]$proxy) {
    $wc = New-Object Net.WebClient
    if ($proxy -eq 'noproxy') { $wc.Proxy = [Net.GlobalProxySelection]::GetEmptyWebProxy() }
    elseif ($proxy) { $wc.Proxy = New-Object Net.WebProxy($proxy) }
    try { return [Text.Encoding]::UTF8.GetString($wc.DownloadData($u)) } finally { $wc.Dispose() }
}

$__proxy = $null
$__s = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
if ($__s -and $__s.ProxyEnable -eq 1 -and $__s.ProxyServer) {
    $__p = "$($__s.ProxyServer)"
    if ($__p -match '=') {
        $__m = [regex]::Match($__p, 'https?=([^;]+)')
        if ($__m.Success) { $__p = $__m.Groups[1].Value } else { $__p = $null }
    }
    if ($__p) {
        if ($__p -notmatch '^https?://') { $__p = "http://$__p" }
        $__proxy = $__p
    }
}

$__src = $null
$__tries = @()
if ($__proxy) { $__tries += ,@($__url, $__proxy) }
$__tries += ,@($__url, 'noproxy')
$__tries += ,@(('https://ghfast.top/' + $__url), 'noproxy')
foreach ($t in $__tries) {
    try { $__src = __FetchUtf8 $t[0] $t[1]; if ($__src) { break } } catch { }
}
if (-not $__src) {
    throw 'Cannot fetch install-core.ps1 from GitHub or mirror. Check your network (enable proxy if you have one), or download manually: https://github.com/lost-dream/semantic-guess/releases/latest'
}
$__sb = [scriptblock]::Create($__src.TrimStart([char]0xFEFF))
if ($args -and $args.Count) { & $__sb @args } else { & $__sb }