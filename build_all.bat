@echo off
chcp 65001 >nul
setlocal

echo [1/6] Stopping services...
net stop NocBoardServer >nul 2>&1
taskkill /F /IM nocboard-server.exe >nul 2>&1
taskkill /F /IM nocboard-tray.exe >nul 2>&1
timeout /t 2 /nobreak >nul
echo       OK

echo [2/6] Tidying modules...
call go mod tidy
if errorlevel 1 (
    echo       FAILED: go mod tidy error
    pause
    exit /b 1
)
echo       OK

echo [3/6] Building server...
call go build -ldflags="-s -w" -o dist\nocboard-server.exe .\cmd\server
if errorlevel 1 (
    echo       FAILED: Server compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-server.exe

echo [4/6] Building agent...
call go build -ldflags="-s -w" -o dist\nocboard-agent.exe .\cmd\agent
if errorlevel 1 (
    echo       FAILED: Agent compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-agent.exe

echo [5/6] Building tray...
call go build -ldflags="-s -w -H=windowsgui" -o dist\nocboard-tray.exe .\cmd\tray
if errorlevel 1 (
    echo       FAILED: Tray compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-tray.exe

echo [6/6] Compiling installers...
set "ISCC_PATH="
if exist "C:\Program Files (x86)\Inno Setup 7\ISCC.exe" (
    set "ISCC_PATH=C:\Program Files (x86)\Inno Setup 7\ISCC.exe"
) else if exist "C:\Program Files\Inno Setup 7\ISCC.exe" (
    set "ISCC_PATH=C:\Program Files\Inno Setup 7\ISCC.exe"
) else if exist "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" (
    set "ISCC_PATH=C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
) else if exist "C:\Program Files\Inno Setup 6\ISCC.exe" (
    set "ISCC_PATH=C:\Program Files\Inno Setup 6\ISCC.exe"
)

if "%ISCC_PATH%"=="" (
    echo       FAILED: Inno Setup not found!
    echo       Please install Inno Setup 6 or 7 from https://jrsoftware.org/isdl.php
    pause
    exit /b 1
)

echo       Found: %ISCC_PATH%

"%ISCC_PATH%" installer\server.iss
if errorlevel 1 (
    echo       FAILED: Server installer compilation error
    pause
    exit /b 1
)
echo       OK: dist\NocBoard-Server-Setup.exe

"%ISCC_PATH%" installer\agent.iss
if errorlevel 1 (
    echo       FAILED: Agent installer compilation error
    pause
    exit /b 1
)
echo       OK: dist\NocBoard-Agent-Setup.exe

echo.
echo ========================================
echo ALL DONE! Check dist/ folder.
echo ========================================
pause