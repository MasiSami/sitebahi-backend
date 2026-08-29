@echo off
REM ===========================================================================
REM SITEBAHI - re-apply the local patch to Flutter's Windows toolchain check.
REM
REM Run this ONCE after installing Flutter, and again after every
REM `flutter upgrade` or `flutter channel` - both replace Flutter's source tree
REM and take the patch with them.
REM
REM What it fixes: `flutter build windows` looks for Visual Studio with
REM vswhere.exe, which only reports installations the Visual Studio Installer
REM still has metadata for. That metadata lives in the same folder as the
REM multi-gigabyte download cache, so a disk cleanup can delete it and leave a
REM perfectly good compiler that flutter refuses to see. The patch lets
REM FLUTTER_WINDOWS_VS_PATH name the toolchain directly, and checks the folder
REM really holds a compiler before believing it.
REM
REM Safe to run twice - it notices its own patch and does nothing.
REM ===========================================================================

setlocal
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  patch Flutter for Windows builds
echo  ============================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0patch_flutter_windows.ps1" %*
set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" (
    echo  Nothing was changed.
    echo.
    endlocal
    pause
    exit /b 1
)

echo  Next: scripts\build_windows.bat
echo.
endlocal
pause
exit /b 0
