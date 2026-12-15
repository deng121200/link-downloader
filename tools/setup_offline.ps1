# 一键准备开发环境：Python 虚拟环境、便携版 Go、ffmpeg、Deno。
#
#   powershell -ExecutionPolicy Bypass -File tools\setup_offline.ps1
#
# 联网下载时会核对 sha256；下载包放在 .toolchain\downloads，已经下好且校验通过的不重复下。
# 不联网的做法（把 .toolchain 和 .venv 打包拷到无网机器上）见 docs\离线构建.md。
[CmdletBinding()]
param(
    # 跳过下载，只检查现有文件
    [switch]$CheckOnly,
    # Python 解释器（默认用 PATH 里的 python）
    [string]$Python = 'python'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Toolchain = Join-Path $Root '.toolchain'
$Downloads = Join-Path $Toolchain 'downloads'

# 下载项：名字、地址、sha256（改版本时一起改；地址和校验值都来自各自项目的官方发布页）
$Assets = @(
    @{ Name = 'go1.27.4.windows-amd64.zip'; Url = 'https://go.dev/dl/go1.27.4.windows-amd64.zip'
       Sha256 = '178ab98950ac69ab25069307dc6ade79f3816e414cce95b4da166a115cde1e7e'; Kind = 'go' }
    @{ Name = 'ffmpeg-N-129978-g46e2524486-win64-gpl-shared.zip'
       Url = 'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-2026-12-14-05-01/ffmpeg-N-129978-g46e2524486-win64-gpl-shared.zip'
       Sha256 = '5af95a2fdac23cc9b3131e1fd359ed1b336cc103a4fd39ab5ed43be2d49b5034'; Kind = 'ffmpeg' }
    @{ Name = 'deno-2.9.9-x86_64-pc-windows-msvc.zip'
       Url = 'https://github.com/denoland/deno/releases/download/v2.9.9/deno-x86_64-pc-windows-msvc.zip'
       Sha256 = 'efdeb5d780faba02b4af2dddaaae6b360c188f97f0e43774df56e0240b7aeade'; Kind = 'deno' }
)

function Write-Step([string]$Text) { Write-Host "`n== $Text" -ForegroundColor Cyan }
function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }

function Get-Asset($Asset) {
    $path = Join-Path $Downloads $Asset.Name
    if (Test-Path -LiteralPath $path) {
        if ((Get-Sha256 $path) -eq $Asset.Sha256) {
            Write-Host "  已下载且校验通过：$($Asset.Name)"
            return $path
        }
        Write-Host "  已有的文件校验不过，重新下载：$($Asset.Name)" -ForegroundColor Yellow
        Remove-Item -LiteralPath $path -Force
    }
    if ($CheckOnly) { throw "缺少 $($Asset.Name)（-CheckOnly 不会下载）" }
    New-Item -ItemType Directory -Force -Path $Downloads | Out-Null
    Write-Host "  下载 $($Asset.Name) ..."
    $part = "$path.part"
    Invoke-WebRequest -Uri $Asset.Url -OutFile $part -UseBasicParsing
    $got = Get-Sha256 $part
    if ($got -ne $Asset.Sha256) {
        Remove-Item -LiteralPath $part -Force
        throw "校验不通过：$($Asset.Name)`n  期望 $($Asset.Sha256)`n  实际 $got"
    }
    Move-Item -LiteralPath $part -Destination $path -Force
    Write-Host "  校验通过"
    return $path
}

# ---------------------------------------------------------------- 1. Python 虚拟环境
Write-Step 'Python 虚拟环境'
$venvPy = Join-Path $Root '.venv\Scripts\python.exe'
if (Test-Path -LiteralPath $venvPy) {
    Write-Host "  已存在：$venvPy"
} elseif ($CheckOnly) {
    throw '缺少 .venv（-CheckOnly 不会创建）'
} else {
    # 项目路径太长时（PySide6 的深层文件超过 260 字符），用短盘符建虚拟环境
    $drive = $null
    if ($Root.Length -gt 60) {
        $drive = 'L:'
        if (-not (Test-Path $drive)) { & subst.exe $drive $Root | Out-Null }
        $work = $drive
    } else {
        $work = $Root
    }
    try {
        & $Python -m venv (Join-Path $work '.venv')
        if ($LASTEXITCODE -ne 0) { throw "python -m venv 失败（退出码 $LASTEXITCODE）" }
    } finally {
        if ($drive) { & subst.exe $drive /D | Out-Null }
    }
    Write-Host "  已创建"
}
if (-not $CheckOnly) {
    Write-Host '  安装依赖（requirements.txt）...'
    & $venvPy -m pip install --disable-pip-version-check -r (Join-Path $Root 'requirements.txt')
    if ($LASTEXITCODE -ne 0) { throw "pip install 失败（退出码 $LASTEXITCODE）" }
    Write-Host '  安装测试用的 requests...'
    & $venvPy -m pip install --disable-pip-version-check requests
    if ($LASTEXITCODE -ne 0) { throw 'pip install requests 失败' }
}

# ---------------------------------------------------------------- 2. 便携版 Go
Write-Step 'Go 工具链'
$goExe = Join-Path $Toolchain 'go\bin\go.exe'
if (-not (Test-Path -LiteralPath $goExe)) {
    $zip = Get-Asset ($Assets | Where-Object Kind -eq 'go')
    if (-not $CheckOnly) {
        Write-Host '  解压到 .toolchain\go ...'
        Expand-Archive -LiteralPath $zip -DestinationPath $Toolchain -Force
    }
}
& $goExe version

# ---------------------------------------------------------------- 3. ffmpeg
Write-Step 'ffmpeg'
$ffDir = Join-Path $Root 'ffmpeg'
if (-not (Test-Path -LiteralPath (Join-Path $ffDir 'ffmpeg.exe'))) {
    $zip = Get-Asset ($Assets | Where-Object Kind -eq 'ffmpeg')
    if (-not $CheckOnly) {
        Write-Host '  解压 bin\ 下的 ffmpeg.exe、ffprobe.exe 和 dll ...'
        $tmp = Join-Path $Toolchain 'ffmpeg-tmp'
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
        Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
        $bin = Join-Path $tmp (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).Name
        $bin = Join-Path $bin 'bin'
        New-Item -ItemType Directory -Force -Path $ffDir | Out-Null
        Get-ChildItem -LiteralPath $bin -File | Where-Object { $_.Name -in @('ffmpeg.exe', 'ffprobe.exe') -or $_.Extension -eq '.dll' } |
            ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination (Join-Path $ffDir $_.Name) -Force }
        Remove-Item -LiteralPath $tmp -Recurse -Force
    }
}
& (Join-Path $ffDir 'ffmpeg.exe') -version | Select-Object -First 1

# ---------------------------------------------------------------- 4. Deno（YouTube 组件）
Write-Step 'Deno'
$denoExe = Join-Path $Root 'runtime\deno.exe'
if (-not (Test-Path -LiteralPath $denoExe)) {
    $zip = Get-Asset ($Assets | Where-Object Kind -eq 'deno')
    if (-not $CheckOnly) {
        Write-Host '  解压到 runtime\deno.exe ...'
        New-Item -ItemType Directory -Force -Path (Join-Path $Root 'runtime') | Out-Null
        Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $Root 'runtime') -Force
    }
}
& $denoExe --version | Select-Object -First 1

# ---------------------------------------------------------------- 5. 网盘引擎依赖
Write-Step '网盘引擎的 Go 依赖'
if (Test-Path -LiteralPath (Join-Path $Root 'pan\vendor\modules.txt')) {
    Write-Host '  已固化在 pan\vendor：编译时用 -mod=vendor，不需要联网'
} else {
    Write-Host '  pan\vendor 不存在：现在固化（需要联网）' -ForegroundColor Yellow
    if (-not $CheckOnly) {
        Push-Location (Join-Path $Root 'pan')
        try {
            # 直连 proxy.golang.org 在国内通常不通；goproxy.cn 是国内镜像
            $env:GOPROXY = 'https://goproxy.cn,direct'
            $env:GOSUMDB = 'sum.golang.google.cn'
            & $goExe mod vendor
            if ($LASTEXITCODE -ne 0) { throw 'go mod vendor 失败' }
        } finally {
            Pop-Location
            Remove-Item Env:GOPROXY -ErrorAction SilentlyContinue
            Remove-Item Env:GOSUMDB -ErrorAction SilentlyContinue
        }
    }
}

Write-Host "`n准备完成。接下来：`n  编译并运行源码版：双击 启动.bat（或 tools\build_all.ps1 -Run）`n  打包：双击 打包.bat（或 tools\build_all.ps1 -Package）" -ForegroundColor Green