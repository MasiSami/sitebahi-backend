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

REM ---- 2. Point the build at the C++ toolchain -------------------------------
REM Flutter finds Visual Studio with vswhere.exe, which reports only the
REM installations the Visual Studio Installer still holds metadata for, under
REM %ProgramData%\Microsoft\VisualStudio\Packages. That folder is also the
REM multi-gigabyte download cache, so a disk cleanup - or an install run with
REM --nocache - deletes the instance records and leaves a complete, working
REM compiler that vswhere no longer mentions. Flutter then refuses to build,
REM naming a toolchain that is sitting right there on the disk.
REM
REM Two separate things are needed to get past that, and BOTH are required:
REM
REM   1. FLUTTER_WINDOWS_VS_PATH, read by the local patch in
REM      packages\flutter_tools\lib\src\windows\visual_studio.dart. It gets
REM      flutter's own check to pass. Re-apply it after any flutter upgrade with
REM      scripts\patch_flutter_windows.bat - an upgrade overwrites Flutter's
REM      source tree and takes the patch with it.
REM
REM   2. CMAKE_GENERATOR_INSTANCE in the CMake cache, which is what actually
REM      tells the Visual Studio generator where the toolchain lives. Setting it
REM      as an environment variable does NOT work - CMake reads that name only
REM      from the cache, and ignores the environment entirely. It has to be
REM      seeded into build\windows\x64\CMakeCache.txt before the first configure,
REM      which is what the block below does.
REM
REM With Visual Studio installed normally, neither is needed and both are
REM harmless: the detection below simply finds the real installation and passes
REM its own path along.
call :find_toolchain

REM ---- 3. Is the Windows toolchain complete? --------------------------------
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
    echo.
    if defined VSPATH (
        echo      A compiler WAS found at !VSPATH!, so this is the vswhere problem:
        echo      the files are there but the installer records that flutter reads
        echo      are gone. Teach flutter to trust the path directly:
        echo.
        echo        scripts\patch_flutter_windows.bat
        echo.
        echo      then run this script again. Re-run that patch after any
        echo      flutter upgrade, which overwrites Flutter's own source tree.
    )
    goto :fail
)
echo        toolchain OK.

REM ---- 4. Dependencies ------------------------------------------------------
echo  [2/5] Fetching packages...
call flutter pub get || goto :fail

REM ---- 5. Sanity: it must analyse and test clean before it ships ------------
echo  [3/5] Analysing...
call flutter analyze || goto :fail
echo  [4/5] Running tests...
REM One file at a time: several suites open a real SQLite database and override
REM the target platform, and running those in parallel makes them see each
REM other's state.
call flutter test --concurrency=1 || goto :fail

REM ---- 6. The build ---------------------------------------------------------
REM A copy of SITEBAHI left running holds a lock on the exe the linker is about
REM to overwrite, and the error it produces names a file, not a cause. Close it
REM first. Nothing is lost by doing so - the app writes every change to its
REM database as it is made, so there is no unsaved work to take with it.
tasklist /fi "imagename eq sitebahi.exe" 2>nul | findstr /i "sitebahi.exe" >nul
if not errorlevel 1 (
    echo  Closing a running SITEBAHI so the new build can replace it...
    taskkill /f /im sitebahi.exe >nul 2>nul
    REM Windows releases the file handle a moment after the process goes.
    ping -n 3 127.0.0.1 >nul
)

echo  [5/5] Compiling the release build ^(this takes a few minutes^)...
call :read_secrets
call flutter build windows --release %DEFINES% || goto :fail

set "RELEASE_DIR=build\windows\x64\runner\Release"
if not exist "%RELEASE_DIR%\sitebahi.exe" (
    echo  [X] The build reported success but %RELEASE_DIR%\sitebahi.exe is missing.
    goto :fail
)

echo.
echo  Portable build ready:  %CD%\%RELEASE_DIR%
echo.

REM ---- 7. Installer, if Inno Setup is available -----------------------------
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

REM ===========================================================================
REM Turn secrets.properties into --dart-define arguments.
REM
REM The file is deliberately absent from git, so a fresh clone still builds: a
REM missing file means the compiled-in defaults are used, and the build says so
REM rather than stopping. What it must NOT do is pass an empty value - an empty
REM --dart-define overrides the default with "", which for the activation secret
REM would sign every code with nothing at all.
REM
REM Parsed with eol=# so the comments in that file cannot become values, and with
REM delims== so a secret containing "=" survives... which is why tokens=1,* is
REM used rather than tokens=1,2.
REM ===========================================================================
:read_secrets
set "DEFINES="
set "SECFILE=%CD%\secrets.properties"
if not exist "%SECFILE%" (
    echo  [!] No secrets.properties - building with the public default activation
    echo      secret. Fine for a test build; for anything you hand to a buyer, see
    echo      the comments in that file.
    exit /b 0
)
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%SECFILE%") do call :add_define "%%a" "%%b"
echo        secrets.properties applied.
exit /b 0

:add_define
set "K=%~1"
set "V=%~2"
if "%V%"=="" exit /b 0
if /i "%K%"=="activation_secret" set "DEFINES=!DEFINES! --dart-define=SITEBAHI_ACTIVATION_SECRET=%V%"
if /i "%K%"=="upi_vpa"           set "DEFINES=!DEFINES! --dart-define=SITEBAHI_UPI_VPA=%V%"
if /i "%K%"=="upi_name"          set "DEFINES=!DEFINES! --dart-define=SITEBAHI_UPI_NAME=%V%"
if /i "%K%"=="pay_url"           set "DEFINES=!DEFINES! --dart-define=SITEBAHI_PAY_URL=%V%"
REM The owner's list. Only https is accepted by the app; an http:// value here is
REM silently ignored at runtime and the build behaves as if it had no endpoint.
REM See docs\OWNER-BACKEND.md.
if /i "%K%"=="events_url"        set "DEFINES=!DEFINES! --dart-define=SITEBAHI_EVENTS_URL=%V%"
if /i "%K%"=="backend_url"        set "DEFINES=!DEFINES! --dart-define=SITEBAHI_BACKEND_URL=%V%"
exit /b 0

REM ===========================================================================
REM Find the C++ toolchain and tell both flutter and CMake where it is.
REM
REM Written flat, with gotos instead of parenthesised blocks, on purpose:
REM %ProgramFiles(x86)% expands to a path containing a ")", and inside an
REM if(...) block cmd matches that against the block's own closing bracket and
REM ends it early. Single statements and `if defined`, which never expands a
REM value at all, cannot be caught out that way.
REM ===========================================================================
:find_toolchain
set "VSPATH="
set "VSVER="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" goto :vs_fallbacks

REM -requires filters to installations that actually carry the C++ compiler, so
REM a Visual Studio with only the .NET workload is not offered up as an answer.
for /f "usebackq tokens=*" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do set "VSPATH=%%i"
for /f "usebackq tokens=*" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationVersion 2^>nul`) do set "VSVER=%%i"

:vs_fallbacks
REM Where to look when vswhere cannot help - the compiler is on the disk but its
REM installer records are gone. Add your own install path here if it is
REM somewhere else, or set FLUTTER_WINDOWS_VS_PATH before running this script.
if defined FLUTTER_WINDOWS_VS_PATH if not defined VSPATH call :try_vs "%FLUTTER_WINDOWS_VS_PATH%"
if not defined VSPATH call :try_vs "D:\BuildTools"
if not defined VSPATH call :try_vs "C:\BuildTools"
if not defined VSPATH call :try_vs "%ProgramFiles(x86)%\Microsoft Visual Studio\2022\BuildTools"
if not defined VSPATH call :try_vs "%ProgramFiles%\Microsoft Visual Studio\2022\BuildTools"
if not defined VSPATH call :try_vs "%ProgramFiles%\Microsoft Visual Studio\2022\Community"

REM Nothing found. Say nothing: the flutter doctor check that follows explains
REM the situation far better than a guess from here could.
if not defined VSPATH exit /b 0

if not defined VSVER call :guess_vs_version
set "FLUTTER_WINDOWS_VS_PATH=%VSPATH%"
set "FLUTTER_WINDOWS_VS_VERSION=%VSVER%"
echo  C++ toolchain: %VSPATH%  ^(%VSVER%^)
call :seed_cmake_instance
exit /b 0

:try_vs
REM VC\Tools\MSVC is the compiler itself, so its presence is the one check worth
REM making: it is what the flutter patch validates too.
if exist "%~1\VC\Tools\MSVC" set "VSPATH=%~1"
exit /b 0

REM ===========================================================================
REM Work out a version string for the toolchain.
REM
REM Only needed when vswhere could not tell us, which is the same situation that
REM makes the whole override necessary. CMake will not take a bare path for an
REM instance it does not know about:
REM
REM   "The directory exists, but the instance is not known to the Visual Studio
REM    Installer, and no 'version=' field was given."
REM
REM What it does with the version is check its SHAPE, not its truth: four
REM integer components, the first matching the generator's major version. Tested
REM against this machine's toolchain, 17.14.51.32402 and 17.0.0.0 were both
REM accepted for the same folder, while 17.0.0 was refused with "the version
REM field is not 4 integer components starting in 17".
REM
REM So MSBuild's own file version does the job - it has that shape, and its
REM major matches the Visual Studio it shipped with, so a 2019 install gets a 16
REM and a 2022 install a 17 without anything being hardcoded here.
REM ===========================================================================
:guess_vs_version
set "VERTMP=%TEMP%\sitebahi_vsver.txt"
powershell -NoProfile -Command "$v = ''; $p = $env:VSPATH + '\MSBuild\Current\Bin\MSBuild.exe'; if (Test-Path $p) { $v = (Get-Item $p).VersionInfo.FileVersion }; if (($v -split '\.').Count -ne 4) { $v = '17.0.0.0' }; $v" >"%VERTMP%" 2>nul
set "VSVER="
if exist "%VERTMP%" set /p VSVER=<"%VERTMP%"
del "%VERTMP%" 2>nul
if not defined VSVER set "VSVER=17.0.0.0"
exit /b 0

REM ===========================================================================
REM Seed CMAKE_GENERATOR_INSTANCE into the CMake cache.
REM
REM This is the half that CMake insists on. `flutter build windows` runs CMake
REM with the Visual Studio generator, and that generator locates the toolchain
REM through the CMAKE_GENERATOR_INSTANCE cache entry. It is a cache variable
REM only: exporting it into the environment has no effect whatsoever, which is
REM an easy hour to lose. Writing it into a fresh cache before the first
REM configure does work, and is what happens here.
REM
REM A cache that already names this toolchain is left alone. One that names
REM something else cannot simply be appended to - CMake stops rather than accept
REM an instance that appeared after the fact - so the whole configure directory
REM is cleared and rebuilt from the one line. That costs a full recompile, which
REM is why it only happens when the cache really does point elsewhere.
REM ===========================================================================
:seed_cmake_instance
set "CMDIR=build\windows\x64"
set "CMCACHE=%CMDIR%\CMakeCache.txt"
set "CMPATH=%VSPATH:\=/%"
if not exist "%CMCACHE%" goto :seed_write

REM Matched on the path alone, with or without a version after it: two spellings
REM of the same toolchain are not worth a seven-minute recompile.
findstr /R /C:"CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%," /C:"CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%$" "%CMCACHE%" >nul 2>nul
if not errorlevel 1 goto :seed_kept

echo  CMake cache points elsewhere - clearing %CMDIR% for a clean configure.
rmdir /s /q "%CMDIR%" 2>nul

:seed_write
if not exist "%CMDIR%" mkdir "%CMDIR%"
>"%CMCACHE%" echo CMAKE_GENERATOR_INSTANCE:INTERNAL=%CMPATH%,version=%VSVER%
echo  CMake cache seeded with the toolchain path.
exit /b 0

:seed_kept
echo  CMake cache already points at this toolchain.
exit /b 0
