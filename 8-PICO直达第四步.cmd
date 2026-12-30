@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
set "LAB=%~dp0Windows成品"
set "ENGINE=%LAB%\BraggLab.exe"
set "MISSING="
set "AUTO="
if /i "%~1"=="--check" set "AUTO=yes"
if /i "%~1"=="--smoke" set "AUTO=yes"
for %%F in (BraggLab.exe BraggLab.pck) do (
    if not exist "%LAB%\%%F" set "MISSING=%%F"
    for %%G in ("%LAB%\%%F") do if "%%~zG"=="0" set "MISSING=%%F"
)
if defined MISSING (
    echo 缺少文件或文件为空 "%LAB%\%MISSING%"
    echo 请完整解压体验包，保留 BraggLab.exe 和 BraggLab.pck。
    if not defined AUTO pause
    exit /b 1
)
if /i "%~1"=="--check" (
    echo OK %~nx0 "%LAB%"
    exit /b 0
)
if not defined BRAGG_SMOKE_LOG set "BRAGG_SMOKE_LOG=%TEMP%\Bragg-smoke-%RANDOM%.log"
if /i "%~1"=="--smoke" (
    start "" /wait /d "%LAB%" "%ENGINE%" --xr-mode off --log-file "%BRAGG_SMOKE_LOG%" --quit-after 30 -- --vr --crest
    if errorlevel 1 exit /b 1
    exit /b 0
)
start "" /d "%LAB%" "%ENGINE%" --xr-mode on -- --vr --crest
if errorlevel 1 (
    echo 无法启动 "%ENGINE%"。请检查运行权限。
    pause
    exit /b 1
)
exit /b 0
