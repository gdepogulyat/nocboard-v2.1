@echo off
chcp 65001 >nul
setlocal

echo [1/7] Stopping services...
net stop NocBoardServer >nul 2>&1
net stop NocBoardAgent >nul 2>&1
taskkill /F /IM nocboard-server.exe >nul 2>&1
taskkill /F /IM nocboard-agent.exe >nul 2>&1
timeout /t 2 /nobreak >nul
echo       OK

echo [2/7] Tidying modules...
call go mod tidy
if errorlevel 1 (
    echo       FAILED: go mod tidy error
    pause
    exit /b 1
)
echo       OK

echo [3/7] Building server (windows)...
set GOOS=windows
set GOARCH=amd64
set CGO_ENABLED=0
call go build -ldflags="-s -w" -o dist\nocboard-server.exe .\cmd\server
if errorlevel 1 (
    echo       FAILED: Server compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-server.exe

echo [4/7] Building agent (windows)...
call go build -ldflags="-s -w" -o dist\nocboard-agent.exe .\cmd\agent
if errorlevel 1 (
    echo       FAILED: Agent compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-agent.exe

echo [5/7] Building server (linux)...
set GOOS=linux
set GOARCH=amd64
set CGO_ENABLED=0
call go build -ldflags="-s -w" -o dist\nocboard-server-linux .\cmd\server
if errorlevel 1 (
    echo       FAILED: Linux server compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-server-linux

echo [6/7] Building agent (linux)...
call go build -ldflags="-s -w" -o dist\nocboard-agent-linux .\cmd\agent
if errorlevel 1 (
    echo       FAILED: Linux agent compilation error
    pause
    exit /b 1
)
echo       OK: dist\nocboard-agent-linux

echo [7/7] Compiling installers...
set GOOS=windows
set GOARCH=amd64
set CGO_ENABLED=0

set "ISCC_PATH="
if exist "C:\Program Files (x86)\Inno Setup 7\ISCC.exe" set "ISCC_PATH=C:\Program Files (x86)\Inno Setup 7\ISCC.exe"
if exist "C:\Program Files\Inno Setup 7\ISCC.exe" set "ISCC_PATH=C:\Program Files\Inno Setup 7\ISCC.exe"
if exist "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" set "ISCC_PATH=C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
if exist "C:\Program Files\Inno Setup 6\ISCC.exe" set "ISCC_PATH=C:\Program Files\Inno Setup 6\ISCC.exe"

if "%ISCC_PATH%"=="" (
    echo       FAILED: Inno Setup not found!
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