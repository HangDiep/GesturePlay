@echo off
cd /d "%~dp0"
title GesturePlay - May chu Tai khoan (Port 8000)

echo ========================================================
echo        GESTUREPLAY - KHOI DONG MAY CHU TAI KHOAN
echo ========================================================
echo.

echo [1/3] Kiem tra dich vu PostgreSQL...
net start postgresql-x64-17 >nul 2>&1
echo [OK] PostgreSQL service da duoc kiem tra.
echo.

echo [2/3] Cap nhat cau truc co so du lieu...
".venv-api\Scripts\python.exe" -m backend init-db
if %errorlevel% neq 0 (
    echo.
    echo [CANH BAO] Chua ket noi duoc PostgreSQL!
    echo Vui long kiem tra PostgreSQL da bat va mat khau trong file .env.
    echo.
    pause
    exit /b 1
)
echo.

echo [3/3] Dang khoi chay API Server tai cong 8000...
echo.
".venv-api\Scripts\python.exe" -m backend serve --host 0.0.0.0 --port 8000

echo.
pause
