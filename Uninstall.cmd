@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0service\Install.ps1" -Uninstall
