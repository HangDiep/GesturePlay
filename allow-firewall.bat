@echo off
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -Command "Start-Process cmd -ArgumentList '/c \"\"%~f0\"\"' -Verb RunAs"
    exit /b
)

title GesturePlay - Mo toan bo Tuong lua cho Backend
echo ========================================================
echo   DANG MO TUONG LUA CHO GESTUREPLAY VA PYTHON...
echo ========================================================
echo.

:: 1. Mo Port 8000
netsh advfirewall firewall delete rule name="GesturePlay" >nul 2>&1
netsh advfirewall firewall delete rule name="GesturePlay_Port_8000" >nul 2>&1
netsh advfirewall firewall add rule name="GesturePlay_Port_8000" dir=in action=allow protocol=TCP localport=8000 profile=any

:: 2. Cho phep dich danh chuong trinh Python cua backend
netsh advfirewall firewall delete rule name="GesturePlay_Python_API" >nul 2>&1
netsh advfirewall firewall add rule name="GesturePlay_Python_API" dir=in action=allow program="%~dp0.venv-api\Scripts\python.exe" enable=yes profile=any

:: 3. Cho phep ping (ICMP) de kiem tra mang
netsh advfirewall firewall add rule name="GesturePlay_ICMP" protocol=icmpv4:8,any dir=in action=allow profile=any >nul 2>&1

echo.
echo ========================================================
echo  [OK] DA MO THANH CONG CONG 8000 VA PYTHON TREN MOI MANG!
echo ========================================================
echo.
pause
