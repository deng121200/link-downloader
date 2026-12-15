@echo off
chcp 65001 >nul
cd /d "%~dp0"
rem 编译网盘解析下载引擎（Go 编写，源码在 pan 文件夹）：生成 pan\bin\pan-engine.exe
rem 依赖已固化在 pan\vendor：编译时用 -mod=vendor，不需要联网。
rem Go 优先用项目自带的便携版 .toolchain\go（没有就先运行 tools\setup_offline.ps1），其次用系统里的 go。
set "GO=%~dp0.toolchain\go\bin\go.exe"
if not exist "%GO%" (
    where go >nul 2>nul || (
        echo 没有找到 Go：先运行 tools\setup_offline.ps1 准备便携版 Go（见 docs\离线构建.md）
        exit /b 1
    )
    set "GO=go"
    echo 没有找到便携版 Go，改用系统里的 go
)
pushd "%~dp0pan"
set "GOPROXY=off"
set "GOSUMDB=off"
"%GO%" build -mod=vendor -tags nowebtorrent,purego_utp -trimpath -ldflags "-s -w" -o bin\pan-engine.exe .\cmd\pan-engine
set "ERR=%errorlevel%"
popd
if not "%ERR%"=="0" (
    echo 网盘引擎编译失败
    exit /b 1
)
echo 网盘引擎已编译：pan\bin\pan-engine.exe
exit /b 0
