@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
if not defined ENTRY exit /b 2
set "AUTO="
if /i "%~1"=="--check" set "AUTO=yes"
if /i "%~1"=="--smoke" set "AUTO=yes"
if not exist "%ENGINE%" (
    echo 未找到 Godot 编辑器 "%ENGINE%"
    echo BRAGG_GODOT 应指向 Godot 4.7.2 编辑器的完整路径。
    if not defined AUTO pause
    exit /b 1
)
if not exist "%~dp0源码必需文件.txt" (
    echo 缺少 "%~dp0源码必需文件.txt"。请完整解压工程。
    if not defined AUTO pause
    exit /b 1
)
set "MISSING="
for /f "usebackq delims=" %%F in ("%~dp0源码必需文件.txt") do (
    if not defined MISSING if not exist "%LAB%\%%F" set "MISSING=%%F"
    for %%G in ("%LAB%\%%F") do if not defined MISSING if "%%~zG"=="0" set "MISSING=%%F"
)
if defined MISSING (
    echo 缺少工程文件或文件为空 "%LAB%\%MISSING%"
    if not defined AUTO pause
    exit /b 1
)
if /i "%~1"=="--check" (
    echo OK %ENTRY% "%LAB%"
    exit /b 0
)
if /i not "%MODE%"=="editor" (
    echo 正在检查资源。首次启动时将导入模型、声音和字体。
    start "" /wait /d "%LAB%" "%ENGINE%" --headless --xr-mode off --path "%LAB%" --import
    if errorlevel 1 set "MISSING=import"
    for %%F in ("%LAB%\assets\models\*.glb") do if not exist "%LAB%\.godot\imported\%%~nxF-*.scn" set "MISSING=%%~nxF"
    for %%F in ("%LAB%\assets\audio\*.wav") do if not exist "%LAB%\.godot\imported\%%~nxF-*.sample" set "MISSING=%%~nxF"
    if not exist "%LAB%\.godot\imported\NotoSansSC.ttf-*.fontdata" set "MISSING=NotoSansSC.ttf"
    if not exist "%LAB%\.godot\imported\reflection.png-*.ctex" set "MISSING=reflection.png"
)
if defined MISSING (
    echo 资源尚未正确导入 "%MISSING%"。请用 3 号入口打开 Godot 编辑器查看错误。
    if not defined AUTO pause
    exit /b 1
)
if not defined BRAGG_SMOKE_LOG set "BRAGG_SMOKE_LOG=%TEMP%\Bragg-smoke-%RANDOM%.log"
if /i "%~1"=="--smoke" (
    if /i "%MODE%"=="editor" start "" /wait /d "%LAB%" "%ENGINE%" --path "%LAB%" --headless --xr-mode off --editor --log-file "%BRAGG_SMOKE_LOG%" --quit-after 30 "res://main.tscn"
    if /i "%MODE%"=="desktop" start "" /wait /d "%LAB%" "%ENGINE%" --path "%LAB%" --xr-mode off --log-file "%BRAGG_SMOKE_LOG%" --quit-after 30
    if /i "%MODE%"=="vr" start "" /wait /d "%LAB%" "%ENGINE%" --path "%LAB%" --xr-mode off --log-file "%BRAGG_SMOKE_LOG%" --quit-after 30 -- --vr
    if errorlevel 1 exit /b 1
    exit /b 0
)
if /i "%MODE%"=="editor" start "" /d "%LAB%" "%ENGINE%" --path "%LAB%" --xr-mode off --editor "res://main.tscn"
if /i "%MODE%"=="desktop" start "" /d "%LAB%" "%ENGINE%" --path "%LAB%" --xr-mode off
if /i "%MODE%"=="vr" start "" /d "%LAB%" "%ENGINE%" --path "%LAB%" --xr-mode on -- --vr
if errorlevel 1 (
    echo 无法启动 "%ENGINE%"。
    pause
    exit /b 1
)
exit /b 0
