@echo off
chcp 65001 >nul
cd /d "%~dp0"
rem 打包：编译网盘引擎 → PyInstaller → 安装包（Inno Setup 6）→ 免安装版 zip → SHA256SUMS.txt
rem 全部逻辑在 tools\build_all.ps1（-Package），这里只是双击入口。
rem 需要 Inno Setup 6：https://jrsoftware.org/isinfo.php（没有的话只生成免安装版文件夹和 zip）。
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build_all.ps1" -Package
if errorlevel 1 (
    echo 打包失败
    pause
    exit /b 1
)
echo.
echo 完成：dist\链接解析下载器·独立版\LinkDownloaderIndep.exe
pause
