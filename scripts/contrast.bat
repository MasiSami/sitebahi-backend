@echo off
REM ===========================================================================
REM SITEBAHI - readability audit.
REM
REM   scripts\contrast.bat
REM
REM Runs integration_test\contrast_test.dart: the real app, in a real Windows
REM window, over every screen at phone (390x844) and desktop (1400x900) size, in
REM both the light and the dark theme. For every line of text it finds it works
REM out the colour actually painted behind it and computes the WCAG 2.1 contrast
REM ratio, then prints everything under the bar worst-first.
REM
REM WHY IT IS NOT A WIDGET TEST
REM sqflite's futures never complete inside a widget test's fake-async zone, so
REM there every screen sits frozen and empty and the money panels - the ones that
REM went invisible in dark mode - never render at all.
REM
REM YOUR OWN LEDGER IS NOT TOUCHED. A small demo ledger goes into
REM %TEMP%\sitebahi-contrast-<timestamp>.db and is deleted afterwards.
REM
REM No SITEBAHI_STORE define on purpose: the full edition is audited, so the
REM plans and checkout screens are included.
REM ===========================================================================

setlocal EnableDelayedExpansion
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  readability audit
echo  ============================================
echo.

where flutter >nul 2>nul
if errorlevel 1 (
    echo  [X] flutter was not found on your PATH.
    goto :fail
)

REM Same two-part toolchain dance as build_windows.bat / shots.bat.
call :find_toolchain
if defined VSPATH call :seed_cmake_instance

echo  Walking every screen in both themes at two sizes...
echo.
call flutter test integration_test\contrast_test.dart -d windows
if errorlevel 1 (
    echo.
    echo  [X] Unreadable text was found, or the run itself failed. The table
    echo      above names the screen, the two colours and the ratio.
    goto :fail
)

echo.
echo  [OK] Every screen is readable in both themes.
echo.
endlocal
exit /b 0

:fail
echo.
endlocal
exit /b 1

REM ===========================================================================
REM Find the C++ toolchain. build_windows.bat carries the full explanation.
REM ===========================================================================
:find_toolchain
set "VSPATH="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
    for /f "usebackq tokens=*" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do set "VSPATH=%%i"
)
if not defined VSPATH if exist "D:\BuildTools\MSBuild\Current\Bin\MSBuild.exe" set "VSPATH=D:\BuildTools"
if not defined VSPATH if exist "C:\BuildTools\MSBuild\Current\Bin\MSBuild.exe" set "VSPATH=C:\BuildTools"
if not defined VSPATH exit /b 0
if not defined FLUTTER_WINDOWS_VS_PATH set "FLUTTER_WINDOWS_VS_PATH=%VSPATH%"

set "VERTMP=%TEMP%\sitebahi_vsver.txt"
powershell -NoProfile -Command "$v = ''; $p = $env:VSPATH + '\MSBuild\Current\Bin\MSBuild.exe'; if (Test-Path $p) { $v = (Get-Item $p).VersionInfo.FileVersion }; if (($v -split '\.').Count -ne 4) { $v = '17.0.0.0' }; $v" >"%VERTMP%" 2>nul
set "VSVER="
if exist "%VERTMP%" set /p VSVER=<"%VERTMP%"
del "%VERTMP%" 2>nul
if not defined VSVER set "VSVER=17.0.0.0"
echo  Toolchain: %VSPATH%  (%VSVER%)
exit /b 0

:seed_cmake_instance
set "CMDIR=build\windows\x64"
set "CMCACHE=%CMDIR%\CMakeCache.txt"
set "CMPATH=%VSPATH:\=/%"
if not exist "%CMCACHE%" goto :seed_write
findstr /R /C:"CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%," /C:"CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%$" "%CMCACHE%" >nul 2>nul
if not errorlevel 1 exit /b 0
rmdir /s /q "%CMDIR%" 2>nul
:seed_write
if not exist "%CMDIR%" mkdir "%CMDIR%"
>"%CMCACHE%" echo CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%,version=%VSVER%
exit /b 0
