@echo off
REM ===========================================================================
REM SITEBAHI - store screenshots.
REM
REM   scripts\shots.bat
REM
REM Writes the phone screenshots both stores demand:
REM   store\play\screenshots\      1080x2160  (Play, 16:9)
REM   store\appstore\screenshots\  1290x2796  (App Store, 6.9-inch iPhone)
REM
REM HOW IT WORKS, AND WHY THERE IS NO EMULATOR HERE
REM It runs integration_test\screenshots_test.dart, which starts the real app in
REM a real Windows window, seeds a demo ledger into a throwaway database in the
REM temp directory, walks the screens by route name and renders each one through
REM a RepaintBoundary at a pinned size and pixel ratio. That is what makes an
REM exact 1290x2796 iPhone screenshot possible on a Windows machine with no Mac
REM and no simulator: the pixels are the app's own, drawn at the size Apple asks
REM for. Read the header of that test for the longer reasoning.
REM
REM YOUR OWN LEDGER IS NOT TOUCHED. The demo data goes to
REM %TEMP%\sitebahi-shots-<timestamp>.db and is deleted afterwards; the real
REM database at %APPDATA%\SITEBAHI\SITEBAHI\data\sitebahi.db is never opened.
REM
REM The PNGs come out as opaque RGB, not RGBA: the test encodes them itself for
REM that reason, because App Store Connect can reject an image that carries an
REM alpha channel. Nothing has to be run over them afterwards - what lands in
REM those two folders is what gets uploaded.
REM
REM The run takes 3-10 minutes the first time, because it compiles the Windows
REM app before it can photograph it.
REM ===========================================================================

setlocal EnableDelayedExpansion
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  store screenshots
echo  ============================================
echo.

where flutter >nul 2>nul
if errorlevel 1 (
    echo  [X] flutter was not found on your PATH.
    goto :fail
)

REM ---- The C++ toolchain, same two-part dance as build_windows.bat ----------
REM 1. FLUTTER_WINDOWS_VS_PATH gets flutter's own Visual Studio check to pass.
REM 2. CMAKE_GENERATOR_INSTANCE, which must be in the CMake cache and cannot be
REM    passed through the environment, tells the generator where MSVC lives.
REM Both are harmless on a machine where Visual Studio is registered normally.
call :find_toolchain
if defined VSPATH call :seed_cmake_instance

echo  [1/2] Running the app and photographing it...
echo.
REM SITEBAHI_STORE=play is not cosmetic here: it is what makes the screenshots
REM show the store edition of the app, with no upgrade row and no paid tier. A
REM listing image that advertises a purchase the store build cannot make is a
REM review finding on both stores.
call flutter test integration_test\screenshots_test.dart -d windows --dart-define=SITEBAHI_STORE=play
if errorlevel 1 (
    echo.
    echo  [X] The screenshot run failed. The output above is flutter's own.
    echo.
    echo      If it mentions Visual Studio or CMake, run scripts\build_windows.bat
    echo      once - it explains the toolchain problem in detail and fixes the
    echo      CMake cache.
    goto :fail
)

echo.
echo  [2/2] Done.
echo.
REM Full path to find.exe on purpose. Started from a Git Bash shell, PATH puts
REM Git's own GNU find first, and that one treats "/c /v" as directories to walk:
REM the counts come out wrong and it prints a screenful of "Permission denied"
REM from C:\$Recycle.Bin and the SQL Server folders on the way.
REM
REM Unquoted on purpose too. Inside for /f the whole pipeline is one string, and
REM a leading quote makes cmd read it as a quoted program name — "'dir ... |
REM "C:\WINDOWS\System32\find.exe" ...' is not recognized". %SystemRoot% has no
REM space in it, so there is nothing to quote for.
set "FIND=%SystemRoot%\System32\find.exe"
for /f %%c in ('dir /b store\play\screenshots\*.png 2^>nul ^| %FIND% /c /v ""') do set "NPLAY=%%c"
for /f %%c in ('dir /b store\appstore\screenshots\*.png 2^>nul ^| %FIND% /c /v ""') do set "NIOS=%%c"
echo   Play      %NPLAY% files  1080x2160  store\play\screenshots\
echo   App Store %NIOS% files  1290x2796  store\appstore\screenshots\
echo.
echo   Play Console needs at least 2 and at most 8 phone screenshots.
echo   App Store Connect needs at least 3 of the 6.9-inch size.
echo   Upload them in filename order - they are numbered to read as a tour.
echo.
endlocal
exit /b 0

:fail
echo.
endlocal
exit /b 1

REM ===========================================================================
REM Find the C++ toolchain. Short version of the same routine in
REM build_windows.bat - that file carries the full explanation of why both
REM halves are needed and what fails without them.
REM ===========================================================================
:find_toolchain
set "VSPATH="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
    for /f "usebackq tokens=*" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do set "VSPATH=%%i"
)
REM A Build Tools install placed by hand is invisible to vswhere when its
REM instance records have been cleaned away, which is common after a disk
REM cleanup. Look where it is usually put.
if not defined VSPATH if exist "D:\BuildTools\MSBuild\Current\Bin\MSBuild.exe" set "VSPATH=D:\BuildTools"
if not defined VSPATH if exist "C:\BuildTools\MSBuild\Current\Bin\MSBuild.exe" set "VSPATH=C:\BuildTools"
if not defined VSPATH exit /b 0

REM Flutter's own check reads this; see the patch in
REM packages\flutter_tools\lib\src\windows\visual_studio.dart, re-applied with
REM scripts\patch_flutter_windows.bat after any flutter upgrade.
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
