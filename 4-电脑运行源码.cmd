@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
set "LAB=%~dp0工程"
set "ENTRY=%~nx0"
set "MODE=desktop"
set "ENGINE=%BRAGG_GODOT%"
if not defined ENGINE set "ENGINE=%~dp0..\双路线实操验证\工具\Godot\Godot_v4.7.2-stable_win64.exe"
if exist "%~dp0自动化测试\启动源码.cmd" "%~dp0自动化测试\启动源码.cmd" "%~1"
echo 缺少 "%~dp0自动化测试\启动源码.cmd"。请完整解压工程。
if /i "%~1"=="--check" exit /b 1
if /i "%~1"=="--smoke" exit /b 1
pause
exit /b 1
