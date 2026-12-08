@echo off
cd /d "%~dp0"
title GesturePlay - Khoi dong Backend va Tunnel Online

echo ========================================================
echo   GESTUREPLAY - KHOI DONG HE THONG TU DONG
echo ========================================================
echo.

echo [1/3] Kiem tra PostgreSQL...
net start postgresql-x64-17 >nul 2>&1

echo [2/3] Khoi dong May chu Backend (Port 8000)...
start "GesturePlay Backend API" cmd /k "".venv-api\Scripts\python.exe" -m backend serve --host 0.0.0.0 --port 8000"

echo [3/3] Cho 3 giay de may chu san sang...
timeout /t 3 >nul

echo.
echo ========================================================
echo   DANG TAO DUONG LINK ONLINE CHO DIEN THOAI...
echo ========================================================
echo.

call npx localtunnel --port 8000
pause

