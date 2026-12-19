@echo off
title BO3 Zone Fixer
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0BO3_Fix_Zone.ps1" %*
echo.
pause
