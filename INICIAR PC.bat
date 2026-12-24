@echo off
title Mi iPod - PC
cd /d "%~dp0pc"
echo Pon esto en la app del iPod (deja esta ventana abierta):
echo.
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1).IPv4Address.IPAddress"`) do echo Direccion: %%i
python servidor.py
pause
