@echo off
REM ===========================================================================
REM SITEBAHI - build the Windows release and wrap it in an installer.
REM
REM Double-click this file, or run it from a terminal. It produces two things:
REM
REM   build\windows\x64\runner\Release\        <- the portable folder (copy it
REM                                               to a USB stick and it runs)
REM   build\installer\SITEBAHI-...-setup.exe   <- the installer to hand out
REM
REM The installer step needs Inno Setup 6 (free): https://jrsoftware.org/isdl.php
REM If it is not installed, the portable folder is still built and this script
REM says so instead of failing silently.
REM ===========================================================================

setlocal enabledelayedexpansion
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  Windows release build
echo  ============================================
echo.

REM ---- 1. Is Flutter here at all? -------------------------------------------
where flutter >nul 2>nul
if errorlevel 1 (
    echo  [X] flutter was not found on your PATH.
    echo      Install it from https://docs.flutter.dev/get-started/install/windows
    goto :fail
)

REM ---- 2. Is the Windows toolchain complete? --------------------------------
REM A missing MSVC component is the commonest reason this build fails, and the
REM raw CMake error it produces is unreadable. Check first.
REM
REM Note the two distinct failures: Visual Studio absent, and Visual Studio
REM present but missing the C++ pieces. flutter doctor reports the second as a
REM warning ([!]) rather than an error, so matching on the category name alone
REM would let an unbuildable setup straight through.
echo  [1/5] Checking the Windows toolchain...
set "DOC=%TEMP%\sitebahi_doctor.txt"
call flutter doctor >"%DOC%" 2>nul

findstr /C:"Visual Studio is missing necessary components" "%DOC%" >nul
if not errorlevel 1 (
    echo.
    echo  [X] Visual Studio is installed, but without the C++ components needed
    echo      to build a Windows app. flutter doctor asks for these:
    echo.
    findstr /C:"MSVC" /C:"CMake tools" /C:"Windows 10 SDK" /C:"Windows 11 SDK" "%DOC%"
    echo.
    echo      The reliable fix is Build Tools 2022 - the compiler with no IDE
    echo      attached. Download vs_BuildTools.exe from https://aka.ms/vs/17/release/vs_BuildTools.exe
    echo      and run, as administrator:
    echo.
    echo        vs_BuildTools.exe --installPath D:\BuildTools ^^
    echo            --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended ^^
    echo            --quiet --norestart --nocache --wait
    echo.
    echo      Install it wherever you like; it is about 3.5 GB.
    echo.
    echo      Two things worth knowing, both learned the hard way:
    echo.
    echo      * Ask for the WORKLOAD, not just the components. Flutter checks with
    echo        vswhere -requires Microsoft.VisualStudio.Workload.VCTools, and that
    echo        id is only recorded when VCTools is installed as a workload. Adding
    echo        VC.Tools.x86.x64 and VC.CMake.Project on their own puts every file
    echo        in place - cl.exe, cmake.exe, the SDK headers - and flutter doctor
    echo        still says "missing necessary components", because it never looks
    echo        at the files.
    echo.
    echo      * Do not try to add C++ to an existing Visual Studio 2019 with
    echo        `vs_installer modify --add`. On 16.11 with installer 3.8.2122 that
    echo        exits 87 ^(ERROR_INVALID_PARAMETER^) in six seconds, changes
    echo        nothing, and writes no log at all.
    echo.
    echo      Then run this script again.
    goto :fail
)

findstr /C:"] Visual Studio" "%DOC%" >nul
if errorlevel 1 (
    echo.
    echo  [X] Visual Studio was not detected at all.
    echo.
    echo      Install "Visual Studio Community" ^(free^) and select the workload
    echo      "Desktop development with C++", which must include:
    echo         - MSVC v143 ^(or v142^) C++ build tools
    echo         - C++ CMake tools for Windows
    echo         - Windows 10/11 SDK
    echo.
    echo      https://visualstudio.microsoft.com/downloads/
    echo      Then run this script again.
    goto :fail
)
echo        toolchain OK.

REM ---- 3. Dependencies ------------------------------------------------------
echo  [2/5] Fetching packages...
call flutter pub get || goto :fail

REM ---- 4. Sanity: it must analyse and test clean before it ships ------------
echo  [3/5] Analysing...
call flutter analyze || goto :fail
echo  [4/5] Running tests...
call flutter test || goto :fail

REM ---- 5. The build ---------------------------------------------------------
echo  [5/5] Compiling the release build ^(this takes a few minutes^)...
call flutter build windows --release || goto :fail

set "RELEASE_DIR=build\windows\x64\runner\Release"
if not exist "%RELEASE_DIR%\sitebahi.exe" (
    echo  [X] The build reported success but %RELEASE_DIR%\sitebahi.exe is missing.
    goto :fail
)

echo.
echo  Portable build ready:  %CD%\%RELEASE_DIR%
echo.

REM ---- 6. Installer, if Inno Setup is available -----------------------------
REM Checked in order: an explicit ISCC_PATH, the default Program Files locations,
REM PATH, then a few off-C: folders. Inno Setup installs with /CURRENTUSER to
REM anywhere, and on a machine short of space on C: that is exactly what happens,
REM so Program Files alone is not a safe assumption.
set "ISCC="
if not "%ISCC_PATH%"=="" if exist "%ISCC_PATH%" set "ISCC=%ISCC_PATH%"
if "%ISCC%"=="" if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if "%ISCC%"=="" if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if "%ISCC%"=="" (
    where iscc >nul 2>nul && set "ISCC=iscc"
)
if "%ISCC%"=="" (
    for %%d in (
        "D:\Tools\InnoSetup\ISCC.exe"
        "D:\Program Files\Inno Setup 6\ISCC.exe"
        "D:\Inno Setup 6\ISCC.exe"
        "E:\Tools\InnoSetup\ISCC.exe"
        "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
    ) do (
        if exist %%d if "!ISCC!"=="" set "ISCC=%%~d"
    )
)

if "%ISCC%"=="" (
    echo  ------------------------------------------------------------------
    echo   Inno Setup 6 was not found, so no installer was built.
    echo   The portable folder above works as-is - zip it and share it.
    echo.
    echo   To get the installer too, install Inno Setup 6 from
    echo     https://jrsoftware.org/isdl.php
    echo   and run this script again.
    echo.
    echo   Installed somewhere unusual? Point at it directly:
    echo     set ISCC_PATH=D:\Tools\InnoSetup\ISCC.exe
    echo     scripts\build_windows.bat
    echo  ------------------------------------------------------------------
    goto :done
)

echo  Building the installer with Inno Setup...
if not exist "build\installer" mkdir "build\installer"
"%ISCC%" "installer\sitebahi.iss" || goto :fail

echo.
echo  ============================================
echo   Done.
echo  ============================================
echo   Installer:  %CD%\build\installer
echo   Portable :  %CD%\%RELEASE_DIR%
echo.
goto :done

:fail
echo.
echo  Build stopped. Nothing was shipped.
echo.
endlocal
pause
exit /b 1

:done
endlocal
pause
exit /b 0
