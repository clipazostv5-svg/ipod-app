@echo off
rem dx12: con el modo normal, el controlador AMD de este PC cerraba Impactor.
set WGPU_BACKEND=dx12
start "" "%LOCALAPPDATA%\Programs\Sidelight\Sidelight-windows-x86_64-portable\Sidelight.exe"
start "" explorer /select,"%~dp0build\MiIpod.ipa"
