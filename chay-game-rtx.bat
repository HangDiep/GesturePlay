@echo off
title Kich hoat Card RTX 3050 cho Game
echo ========================================================
echo   DANG EP MICROSOFT EDGE CHAY BANG CARD NVIDIA RTX 3050
echo ========================================================
echo.

:: 1. Cai dat vao Registry Windows 11: GpuPreference=2 (High Performance RTX 3050)
reg add "HKCU\Software\Microsoft\DirectX\UserGpuPreferences" /v "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" /t REG_SZ /d "GpuPreference=2;" /f >nul 2>&1
reg add "HKCU\Software\Microsoft\DirectX\UserGpuPreferences" /v "C:\Program Files\Google\Chrome\Application\chrome.exe" /t REG_SZ /d "GpuPreference=2;" /f >nul 2>&1

:: 2. Tat cac tien trinh Edge chay ngam dang giu card Intel
echo Dang tat cac tien trinh Edge chay ngam...
taskkill /F /IM msedge.exe >nul 2>&1

:: 3. Khoi dong lai Edge voi RTX 3050
echo Dang mo lai Game tren Microsoft Edge voi RTX 3050...
start "" "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --force_high_performance_gpu http://127.0.0.1:8080

echo.
echo [XONG] Da chuyen sang RTX 3050! Vui long kiem tra bang thong so.
