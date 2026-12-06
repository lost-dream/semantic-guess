# Semantic Guess installer bootstrap. ASCII-only so it parses identically under
# any Windows codepage, with or without BOM, via `irm | iex` or `powershell -File`.
# Usage:
#   irm https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install.ps1 | iex
# The real installer (Chinese messages) is fetched as UTF-8 over HTTPS below.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$__url = 'https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install-core.ps1'
$__src = (Invoke-RestMethod $__url).TrimStart([char]0xFEFF)
$__sb = [scriptblock]::Create($__src)
if ($args -and $args.Count) { & $__sb @args } else { & $__sb }