# Semantic Guess installer bootstrap. ASCII-only so it parses identically under
# any Windows codepage, with or without BOM, via `irm | iex` or `powershell -File`.
# Usage:
#   irm https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install.ps1 | iex
# The real installer (Chinese messages) is fetched as UTF-8 over HTTPS below.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$__url = 'https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install-core.ps1'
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
if ($__proxy) {
    try { $__src = Invoke-RestMethod $__url -Proxy $__proxy } catch { }
}
if (-not $__src) { $__src = Invoke-RestMethod $__url }
$__sb = [scriptblock]::Create($__src.TrimStart([char]0xFEFF))
if ($args -and $args.Count) { & $__sb @args } else { & $__sb }