@echo off
chcp 65001 >nul
cd /d "%~dp0"
rem 第一次运行源码版前先准备环境（Python 虚拟环境、便携版 Go、ffmpeg、Deno）：
rem     powershell -ExecutionPolicy Bypass -File tools\setup_offline.ps1
rem 不联网的做法见 docs\离线构建.md。这里不联网下载任何东西。
if not exist ".venv\Scripts\pythonw.exe" (
    echo 没有找到虚拟环境 .venv：先运行 tools\setup_offline.ps1（见 docs\离线构建.md）
    pause
    exit /b 1
)
if not exist "pan\bin\pan-engine.exe" (
    if not exist ".toolchain\go\bin\go.exe" (
        echo 没有找到网盘引擎 pan\bin\pan-engine.exe，也没有便携版 Go .toolchain\go：
        echo 先运行 tools\setup_offline.ps1（见 docs\离线构建.md）
        pause
        exit /b 1
    )
    echo 正在编译网盘引擎（依赖已固化在 pan\vendor，不需要联网）...
    pushd pan
    set "GOPROXY=off"
    set "GOSUMDB=off"
    "..\.toolchain\go\bin\go.exe" build -mod=vendor -tags nowebtorrent,purego_utp -trimpath -ldflags "-s -w" -o bin\pan-engine.exe .\cmd\pan-engine
    if errorlevel 1 (
        popd
        echo 网盘引擎编译失败
        pause
        exit /b 1
    )
    popd
)
start "" ".venv\Scripts\pythonw.exe" "main.py"
