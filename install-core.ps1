# ============================================================
#  语义猜词（Semantic Guess）一键安装脚本
#  用法（普通 PowerShell 即可，无需管理员）：
#    irm https://raw.githubusercontent.com/lost-dream/semantic-guess/main/install.ps1 | iex
#  流程：下载最新发行包 -> SHA256 校验 -> 解压 -> 桌面快捷方式
#        -> 检测 Chrome（缺失才自动安装）-> 启动软件
# ============================================================
[CmdletBinding()]
param(
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA 'SemanticGuess'),
    [switch]$SkipChrome,
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo = 'lost-dream/semantic-guess'
$ApiHeaders = @{ 'User-Agent' = 'semantic-guess-installer' }

function Write-Step([string]$m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)   { Write-Host "    $m" -ForegroundColor Green }
function Write-Warn([string]$m) { Write-Host "    $m" -ForegroundColor Yellow }

function Get-SystemProxy {
    $s = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($s -and $s.ProxyEnable -eq 1 -and $s.ProxyServer) {
        $p = "$($s.ProxyServer)"
        if ($p -match '=') {
            $m = [regex]::Match($p, 'https?=([^;]+)')
            if (-not $m.Success) { return $null }
            $p = $m.Groups[1].Value
        }
        if ($p -notmatch '^https?://') { $p = "http://$p" }
        return $p
    }
    return $null
}

function Invoke-Rest([string]$Url) {
    $proxy = Get-SystemProxy
    if ($proxy) {
        try { return Invoke-RestMethod $Url -Headers $ApiHeaders -Proxy $proxy } catch { }
    }
    return Invoke-RestMethod $Url -Headers $ApiHeaders
}

$Mirrors = @('https://ghfast.top/', 'https://gh-proxy.com/')

function Download-File([string]$Url, [string]$OutFile, [string]$ExpectedSha256) {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) {
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing
        if ($ExpectedSha256 -and (Get-FileHash $OutFile -Algorithm SHA256).Hash.ToLower() -ne $ExpectedSha256.ToLower()) {
            Remove-Item $OutFile -Force
            throw 'SHA256 校验失败，已删除下载文件。'
        }
        return
    }
    # curl.exe 默认不走 Windows 系统代理；国内 GitHub 下载 CDN 常被限速，
    # 按 直连 -> 系统代理 -> 国内镜像 逐路尝试，低于 200KB/s 持续 20 秒即中止换路。
    # 完整性以 GitHub API 的 digest 为准，镜像被篡改也能发现。
    $proxy = Get-SystemProxy
    $attempts = @()
    $attempts += ,@{ Name = 'GitHub 直连'; Args = @(); Url = $Url }
    if ($proxy) { $attempts += ,@{ Name = '系统代理'; Args = @('--proxy', $proxy); Url = $Url } }
    foreach ($m in $Mirrors) { $attempts += ,@{ Name = "加速镜像"; Args = @(); Url = "$m$Url" } }
    $lastErr = ''
    foreach ($a in $attempts) {
        Write-Host "    尝试 $($a.Name) ..." -ForegroundColor DarkGray
        & curl.exe -sSL --fail --retry 2 --connect-timeout 15 --speed-limit 204800 --speed-time 20 @($a.Args) -o $OutFile $a.Url
        if ($LASTEXITCODE -ne 0) { $lastErr = "curl 退出码 $LASTEXITCODE"; continue }
        if ($ExpectedSha256) {
            $h = (Get-FileHash $OutFile -Algorithm SHA256).Hash.ToLower()
            if ($h -ne $ExpectedSha256.ToLower()) {
                Remove-Item $OutFile -Force
                $lastErr = 'SHA256 不匹配'
                continue
            }
        }
        return
    }
    throw "所有下载通道均失败（最后错误：$lastErr）。请检查网络后重试，或到 Releases 页面手动下载：https://github.com/$Repo/releases/latest"
}

function Get-ChromePath {
    foreach ($key in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe',
                     'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe') {
        $v = (Get-ItemProperty $key -ErrorAction SilentlyContinue).'(default)'
        if ($v -and (Test-Path $v)) { return $v }
    }
    foreach ($p in "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
                   "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
                   "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") {
        if ($p -and (Test-Path $p)) { return $p }
    }
    return $null
}

Write-Host ''
Write-Host '  语义猜词 一键安装' -ForegroundColor Magenta
Write-Host ''

if (-not [Environment]::Is64BitOperatingSystem) { throw '本软件仅支持 64 位 Windows 10 / 11。' }

Write-Step '获取最新发布信息'
$release = Invoke-Rest "https://api.github.com/repos/$Repo/releases/latest"
$zipAsset = $release.assets | Where-Object { $_.name -like 'semantic-guess-*.zip' } | Select-Object -First 1
if (-not $zipAsset) { throw '最新 Release 中未找到软件包（semantic-guess-*.zip）。' }
$shaAsset = $release.assets | Where-Object { $_.name -eq "$($zipAsset.name).sha256" } | Select-Object -First 1
$tag = $release.tag_name
$sizeMB = [math]::Round($zipAsset.size / 1MB)
Write-Ok "版本 $tag ｜ $($zipAsset.name)（约 $sizeMB MB）"

$appDir = Join-Path $InstallRoot $tag
$exe = $null
if (Test-Path $appDir) {
    $exe = Get-ChildItem $appDir -Recurse -Filter 'SemanticGuess.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
}

if ($exe) {
    Write-Ok '检测到已安装的同版本，跳过下载与解压。'
} else {
    New-Item -ItemType Directory -Force -Path $appDir | Out-Null
    $tmp = Join-Path $env:TEMP 'semantic-guess-install'
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $zipPath = Join-Path $tmp $zipAsset.name

    $expectedSha = $null
    if ("$($zipAsset.digest)" -match '^sha256:([0-9a-fA-F]{64})$') {
        $expectedSha = $Matches[1].ToLower()
    } elseif ($shaAsset) {
        $expectedSha = ((Invoke-Rest $shaAsset.browser_download_url) -split '\s+')[0].ToLower()
    }

    Write-Step "下载软件包（约 $sizeMB MB，自动选择可用通道，视网速需要几分钟）"
    Download-File $zipAsset.browser_download_url $zipPath $expectedSha
    if ($expectedSha) { Write-Ok 'SHA256 校验通过' } else { Write-Warn '未获取到校验值，跳过校验。' }

    Write-Step '解压（约 1800 个文件，需要一两分钟）'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $appDir)
    Remove-Item $zipPath -Force

    $exe = Get-ChildItem $appDir -Recurse -Filter 'SemanticGuess.exe' | Select-Object -First 1
    if (-not $exe) { throw '解压完成但未找到 SemanticGuess.exe，请到 GitHub Issues 反馈。' }
}

Write-Step '创建桌面快捷方式'
$desktop = [Environment]::GetFolderPath('Desktop')
$ws = New-Object -ComObject WScript.Shell
$sc = $ws.CreateShortcut((Join-Path $desktop '语义猜词.lnk'))
$sc.TargetPath = $exe.FullName
$sc.WorkingDirectory = $exe.DirectoryName
$sc.IconLocation = "$($exe.FullName),0"
$sc.Description = '语义猜词 - 抖音直播弹幕猜词'
$sc.Save()
Write-Ok '桌面快捷方式「语义猜词」已创建'

if (-not $SkipChrome) {
    $chrome = Get-ChromePath
    if ($chrome) {
        Write-Ok '已检测到 Chrome，跳过安装。'
    } else {
        Write-Step '未检测到 Chrome，下载并静默安装（连接直播需要）'
        $chromeAsset = $release.assets | Where-Object { $_.name -eq 'chrome-installer.zip' } | Select-Object -First 1
        if ($chromeAsset) {
            try {
                $ctmp = Join-Path $env:TEMP ('semantic-guess-chrome-' + [guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Force -Path $ctmp | Out-Null
                $czip = Join-Path $ctmp 'chrome-installer.zip'
                $chromeSha = $null
                if ("$($chromeAsset.digest)" -match '^sha256:([0-9a-fA-F]{64})$') { $chromeSha = $Matches[1].ToLower() }
                Download-File $chromeAsset.browser_download_url $czip $chromeSha
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [System.IO.Compression.ZipFile]::ExtractToDirectory($czip, (Join-Path $ctmp 'x'))
                $setup = Get-ChildItem (Join-Path $ctmp 'x') -Recurse -Filter '*.exe' | Select-Object -First 1
                if ($setup) {
                    $proc = Start-Process $setup.FullName -ArgumentList '/silent', '/install' -PassThru
                    if (-not $proc.WaitForExit(300000)) { try { $proc.Kill() } catch {} }
                }
                $chrome = Get-ChromePath
            } catch {
                Write-Warn "Chrome 自动安装出错：$($_.Exception.Message)"
            }
        }
        if ($chrome) {
            Write-Ok 'Chrome 安装完成'
        } else {
            Write-Warn 'Chrome 自动安装未成功。软件已装好，但连接直播需要 Chrome，'
            Write-Warn '请手动下载安装（国内可访问）：https://www.google.cn/chrome/'
        }
    }
}

if (-not $NoLaunch) {
    Write-Step '启动语义猜词'
    Start-Process $exe.FullName -WorkingDirectory $exe.DirectoryName
}

Write-Host ''
Write-Host '================ 安装完成 ================' -ForegroundColor Green
Write-Host "  安装位置：$($exe.DirectoryName)"
Write-Host '  桌面快捷方式：语义猜词'
Write-Host '  首次使用：在授权窗口点击「免费试用 1 小时」（每台设备限一次）'
Write-Host '  AI 词库 / 语音播报需注册硅基流动：https://cloud.siliconflow.cn/i/bjzf6EEt'
Write-Host '  控制台：http://127.0.0.1:8000/#/control'
Write-Host '  游戏浮层（OBS 加载）：http://127.0.0.1:8000/#/overlay'
Write-Host '  购买卡密 / 更新售后 QQ 群：957620434'
Write-Host '  价格：天卡 10 元 ｜ 月卡 30 元 ｜ 年卡 50 元（送一次远程协助）'
Write-Host '==========================================' -ForegroundColor Green