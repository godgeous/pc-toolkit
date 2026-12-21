@echo off
title PowerShell Script Launcher
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launcher.ps1"
if errorlevel 1 pause
