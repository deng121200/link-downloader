# 一键构建：编译网盘引擎 → （可选）跑测试 → （可选）启动源码版 → （可选）打包。
#
#   powershell -ExecutionPolicy Bypass -File tools\build_all.ps1              # 只编译网盘引擎
#   powershell -ExecutionPolicy Bypass -File tools\build_all.ps1 -Test        # 编译 + 全部测试
#   powershell -ExecutionPolicy Bypass -File tools\build_all.ps1 -Run         # 编译 + 启动源码版
#   powershell -ExecutionPolicy Bypass -File tools\build_all.ps1 -Package     # 编译 + 打包（安装包和免安装版 zip）
#
# 网盘引擎的依赖已经固化在 pan\vendor：编译时用 -mod=vendor、GOPROXY=off，不需要联网。
# 第一次用之前先运行 tools\setup_offline.ps1（或双击 启动.bat，它会自己准备）。
[CmdletBinding()]
param(
    [switch]$Test,        # 跑 Python 和 Go 的全部测试
    [switch]$Run,         # 打包前启动一次源码版（窗口关掉后继续）
    [switch]$Package,     # 生成安装包和免安装版 zip
    [switch]$SkipEngine   # 不重新编译网盘引擎（已经编译好时用）
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Py = Join-Path $Root '.venv\Scripts\python.exe'
$Go = Join-Path $Root '.toolchain\go\bin\go.exe'
$Engine = Join-Path $Root 'pan\bin\pan-engine.exe'
$GoTags = 'nowebtorrent,purego_utp'

function Write-Step([string]$Text) { Write-Host "`n== $Text" -ForegroundColor Cyan }

if (-not (Test-Path -LiteralPath $Py)) { throw "没有找到虚拟环境：$Py`n先运行 tools\setup_offline.ps1" }

# ---------------------------------------------------------------- 1. 网盘引擎
if (-not $SkipEngine) {
    Write-Step '编译网盘引擎（Go，依赖用 pan\vendor，不联网）'
    if (-not (Test-Path -LiteralPath $Go)) {
        throw "没有找到 Go：$Go`n先运行 tools\setup_offline.ps1（没有联网的话见 docs\离线构建.md）"
    }
    $env:GOPROXY = 'off'
    $env:GOSUMDB = 'off'
    Push-Location (Join-Path $Root 'pan')
    try {
        & $Go build -mod=vendor -tags $GoTags -trimpath -ldflags '-s -w' -o $Engine .\cmd\pan-engine
        if ($LASTEXITCODE -ne 0) { throw '网盘引擎编译失败' }
    } finally {
        Pop-Location
        Remove-Item Env:GOPROXY -ErrorAction SilentlyContinue
        Remove-Item Env:GOSUMDB -ErrorAction SilentlyContinue
    }
    Write-Host ("  完成：{0}（{1:N1} MB）" -f $Engine, ((Get-Item -LiteralPath $Engine).Length / 1MB))
} else {
    Write-Step '跳过网盘引擎编译'
    if (-not (Test-Path -LiteralPath $Engine)) { throw "没有找到 $Engine" }
}

# ---------------------------------------------------------------- 2. 测试
if ($Test) {
    Write-Step 'Python：语法检查'
    & $Py -m compileall -q (Join-Path $Root 'app') (Join-Path $Root 'android\app\src\main\python') (Join-Path $Root 'tools')
    if ($LASTEXITCODE -ne 0) { throw '语法检查失败' }

    Write-Step 'Python：软件更新测试'
    # 本机开着系统代理时，本地测试服务器会被代理截走：让 127.0.0.1 不走代理
    $env:NO_PROXY = '127.0.0.1,localhost'
    $env:no_proxy = '127.0.0.1,localhost'
    & $Py (Join-Path $Root 'tools\test_app_update.py')
    if ($LASTEXITCODE -ne 0) { throw 'test_app_update.py 失败' }

    Write-Step 'Python：核心离线回归测试（几分钟）'
    & $Py (Join-Path $Root 'tools\test_core_offline.py')
    if ($LASTEXITCODE -ne 0) { throw 'test_core_offline.py 失败' }

    Write-Step 'Go：格式检查'
    $gofmt = Join-Path $Root '.toolchain\go\bin\gofmt.exe'
    $bad = & $gofmt -l (Join-Path $Root 'pan\cmd') (Join-Path $Root 'pan\internal')
    if ($bad) { throw "Go 源码格式不对（运行 gofmt -w）：`n$($bad -join "`n")" }

    Write-Step 'Go：静态检查和单元测试'
    $env:GOPROXY = 'off'
    $env:GOSUMDB = 'off'
    Push-Location (Join-Path $Root 'pan')
    try {
        & $Go vet -mod=vendor -tags $GoTags ./...
        if ($LASTEXITCODE -ne 0) { throw 'go vet 失败' }
        & $Go test -mod=vendor -tags $GoTags ./...
        if ($LASTEXITCODE -ne 0) { throw 'go test 失败' }
    } finally {
        Pop-Location
        Remove-Item Env:GOPROXY -ErrorAction SilentlyContinue
        Remove-Item Env:GOSUMDB -ErrorAction SilentlyContinue
    }
    Write-Host '  全部通过' -ForegroundColor Green
}

# ---------------------------------------------------------------- 3. 启动源码版
if ($Run) {
    Write-Step '启动源码版（关掉窗口后继续）'
    & (Join-Path $Root '.venv\Scripts\pythonw.exe') (Join-Path $Root 'main.py')
}

# ---------------------------------------------------------------- 4. 打包
if ($Package) {
    Write-Step '打包（PyInstaller + Inno Setup + 免安装版 zip）'
    # dist 里的软件还开着时打包会删到一半失败（正在用的文件删不掉），先检查
    $running = Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and $_.Path -like ([WildcardPattern]::Escape($Root) + '\dist\*')
    }
    if ($running) {
        throw "dist 里的软件还在运行（$($running[0].Path)）：先右键托盘图标选「退出」，再重新打包。"
    }
    foreach ($need in @('ffmpeg\ffmpeg.exe', 'runtime\deno.exe')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $need))) {
            throw "缺少 $need：先运行 tools\setup_offline.ps1"
        }
    }
    # 项目路径太长时 PyInstaller 也会碰到 260 字符限制：临时映射一个短盘符来跑
    $drive = $null
    if ($Root.Length -gt 60) {
        $drive = 'L:'
        if (-not (Test-Path $drive)) { & subst.exe $drive $Root | Out-Null }
        $work = $drive
    } else {
        $work = $Root
    }
    try {
        Push-Location $work
        & (Join-Path $work '.venv\Scripts\python.exe') -m PyInstaller build.spec --noconfirm --clean
        if ($LASTEXITCODE -ne 0) { throw 'PyInstaller 打包失败' }
        $out = Join-Path $work 'dist\链接解析下载器·独立版'
        # ffmpeg 和 Deno 不进 Git，也不进 _internal：和程序文件夹放在一起（安装包、免安装版都带）
        $ffDst = Join-Path $out 'ffmpeg'
        if (Test-Path -LiteralPath $ffDst) { Remove-Item -LiteralPath $ffDst -Recurse -Force }
        Copy-Item -LiteralPath (Join-Path $work 'ffmpeg') -Destination $ffDst -Recurse -Force
        $rtDst = Join-Path $out 'runtime'
        if (Test-Path -LiteralPath $rtDst) { Remove-Item -LiteralPath $rtDst -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $rtDst | Out-Null
        Copy-Item -LiteralPath (Join-Path $work 'runtime\deno.exe') -Destination (Join-Path $rtDst 'deno.exe') -Force
        if (Test-Path -LiteralPath (Join-Path $work 'build')) { Remove-Item -LiteralPath (Join-Path $work 'build') -Recurse -Force }

        # 安装包（Inno Setup 6）
        $ver = ((& (Join-Path $work '.venv\Scripts\python.exe') -c "from app import APP_VERSION; print(APP_VERSION)") |
                Select-Object -Last 1).Trim()
        $iscc = @(
            (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
            (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
            (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
        ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($iscc) {
            & $iscc /Q "/DAppVersion=$ver" (Join-Path $work 'installer.iss')
            if ($LASTEXITCODE -ne 0) { throw '安装包生成失败' }
            Write-Host "  安装包：dist\installer\LinkDownloaderIndep-$ver-windows-setup.exe"
        } else {
            Write-Host '  没有找到 Inno Setup 6，跳过安装包（只生成了免安装版文件夹）' -ForegroundColor Yellow
        }

        # 免安装版 zip
        & (Join-Path $work '.venv\Scripts\python.exe') (Join-Path $work 'tools\make_portable_zip.py')
        if ($LASTEXITCODE -ne 0) { throw '免安装版 zip 生成失败' }

        # 校验值：本地安装包升级时靠它核对
        $installerDir = Join-Path $work 'dist\installer'
        $sums = @()
        Get-ChildItem -LiteralPath $installerDir -File | Where-Object { $_.Name -like 'LinkDownloaderIndep-*' } | Sort-Object Name | ForEach-Object {
            $sums += ('{0}  {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name)
        }
        if ($sums) {
            [System.IO.File]::WriteAllText((Join-Path $installerDir 'SHA256SUMS.txt'), ($sums -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
            Write-Host '  校验值：dist\installer\SHA256SUMS.txt'
        }
    } finally {
        Pop-Location
        if ($drive) { & subst.exe $drive /D | Out-Null }
    }
    Write-Host '  打包完成' -ForegroundColor Green
}