@echo off
rem Con el modo normal, Impactor se cierra por el controlador AMD de este PC.
set WGPU_BACKEND=dx12
start "" "C:\Program Files\PlumeImpactor\plumeimpactor.exe"
start "" explorer /select,"%~dp0build\MiIpod.ipa"
