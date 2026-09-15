@echo off
REM ===========================================================================
REM SITEBAHI - Android release build, one artefact at a time.
REM
REM WHY THIS EXISTS
REM ---------------
REM scripts\build_android.bat does the whole job in one go: analyze, the full
REM test suite, then three back-to-back Flutter builds (per-ABI APKs, the
REM universal APK, the app bundle). On a machine with 8 GB of RAM and an 8 GB
REM page file that is 16 GB of commit limit for everything, and on 31 August 2026
REM it ran out partway through assembleRelease:
REM
REM     ../../runtime/platform/allocation.cc: 22: error: Out of memory.
REM
REM That line is the Dart VM - gen_snapshot, the ahead-of-time compiler - failing
REM a plain malloc, not Gradle failing to size a heap. Nothing was wrong with the
REM project: the Gradle daemon was holding its 3 GB, a browser had most of the
REM rest, and there was no room left to AOT-compile an ABI.
REM
REM So this script does the same builds with two changes:
REM
REM   * it stops the Gradle daemon between every step, which hands ~2-3 GB of
REM     commit back to Windows before the next AOT compile starts, and
REM   * it skips analyze and the test suite, because build_android.bat has just
REM     run them and they cost a few minutes and one more Dart VM each time.
REM
REM Use build_android.bat normally. Use this one when the box is tight, or after
REM build_android.bat has already gone green on analyze and tests and only the
REM build step needs retrying.
REM
REM   scripts\build_android_lowmem.bat            sideload edition (2 APKs + aab)
REM   scripts\build_android_lowmem.bat play       Play edition (one aab)
REM ===========================================================================

setlocal enabledelayedexpansion
cd /d "%~dp0.."

set "MODE=%~1"
if "%MODE%"=="" set "MODE=direct"
set "STOREDEF="
if /i "%MODE%"=="play" set "STOREDEF=--dart-define=SITEBAHI_STORE=play"
if /i not "%MODE%"=="play" if /i not "%MODE%"=="direct" (
    echo  [X] Unknown edition "%MODE%". Use no argument, or: play
    exit /b 1
)

echo.
echo  =================================================
echo   SITEBAHI  -  Android build, low-memory ^(%MODE%^)
echo  =================================================
echo   Analyze and tests are SKIPPED here on purpose.
echo   Run scripts\build_android.bat for the full gate.
echo.

call :read_secrets

REM Worked out before the first build, not after the last one: each artefact is
REM copied out the moment it exists. A later step that fails then leaves the
REM earlier ones already collected instead of taking them down with it.
set "VER=1.0.0"
for /f "tokens=2 delims=: " %%v in ('findstr /b /c:"version:" pubspec.yaml') do (
    for /f "tokens=1 delims=+" %%w in ("%%v") do set "VER=%%w"
)
set "OUT=build\android"
if not exist "%OUT%" mkdir "%OUT%"
REM Clear last time's artefacts for this edition first. An APK that survives a
REM failed build is worse than no APK: it has the right name, the right size and
REM the wrong code in it.
if /i "%MODE%"=="play" (
    if exist "%OUT%\SITEBAHI-%VER%-play.aab" del /q "%OUT%\SITEBAHI-%VER%-play.aab"
) else (
    del /q "%OUT%\SITEBAHI-%VER%-arm64.apk" "%OUT%\SITEBAHI-%VER%-armeabi.apk" "%OUT%\SITEBAHI-%VER%.aab" 2>nul
    REM Editions this script no longer builds - see the comment by the steps.
    del /q "%OUT%\SITEBAHI-%VER%-x64.apk" "%OUT%\SITEBAHI-%VER%-universal.apk" 2>nul
)
set "APKS=build\app\outputs\flutter-apk"
set "AAB=build\app\outputs\bundle\release\app-release.aab"

if /i "%MODE%"=="play" (
    call :step "the Play app bundle - store edition, no paid tier" appbundle "--target-platform android-arm64,android-arm" || goto :fail
    call :grab "%AAB%" "%OUT%\SITEBAHI-%VER%-play.aab"
) else (
    REM THREE STEPS, ONE ABI COMPILING AT A TIME, AND NO x86_64.
    REM
    REM Two different out-of-memory failures got us here, both on 2 September 2026.
    REM
    REM First, `flutter build apk --split-per-abi` compiles all three ABIs in the
    REM same invocation, so three gen_snapshot processes each want most of a
    REM gigabyte at the same moment:
    REM
    REM   zone.cc: 96: error: Out of memory.
    REM   Dart snapshot generator failed with exit code -1073740791
    REM
    REM (-1073740791 is 0xC0000409, a Windows fast-fail, not a Dart bug.) So I
    REM pinned `--target-platform` to one ABI per step. That fixed the snapshots
    REM and broke something else:
    REM
    REM   win32.dart:130:1: Error when reading '...': Insufficient system
    REM   resources exist to complete the requested service
    REM   # There is insufficient memory for the Java Runtime Environment to
    REM   # continue. Native memory allocation (malloc) failed
    REM
    REM That is the *kernel* compile, before any snapshot - and `-dAndroidArchs`
    REM is part of the build-system cache key, so every extra `--target-platform`
    REM step recompiles the whole Dart kernel from scratch. Five steps meant five
    REM kernel compiles, each one loading every reachable library including all of
    REM `win32` (Flutter's dart_plugin_registrant imports the Windows plugins on
    REM every target, so an Android build parses thousands of Win32 bindings it
    REM will never run). On a 16 GB commit limit that is the peak that fails.
    REM
    REM So: three builds, not five.
    REM
    REM   arm64 APK      one kernel, one snapshot. Every Android phone sold since
    REM                  about 2016 runs this - it is the one to hand someone.
    REM   armeabi APK    one kernel, one snapshot. Only for genuinely old 32-bit
    REM                  phones, which a site supervisor may well still be using.
    REM   app bundle     one kernel, two snapshots. Play needs a bundle.
    REM
    REM x86_64 is dropped on purpose. On Android it means an emulator, a Chromebook
    REM or a handful of tablets - no phone - and it was costing a fifth of the
    REM build for that. If it is ever wanted:
    REM   flutter build apk --split-per-abi --target-platform android-x64
    call :step "the arm64 APK"   apk       "--target-platform android-arm64"            || goto :fail
    call :grab "%APKS%\app-release.apk"             "%OUT%\SITEBAHI-%VER%-arm64.apk"
    call :step "the armeabi APK" apk       "--split-per-abi --target-platform android-arm" || goto :fail
    call :grab "%APKS%\app-armeabi-v7a-release.apk" "%OUT%\SITEBAHI-%VER%-armeabi.apk"
    call :step "the app bundle"  appbundle "--target-platform android-arm64,android-arm" || goto :fail
    call :grab "%AAB%"                              "%OUT%\SITEBAHI-%VER%.aab"
)

echo.
echo  ============================================
echo   Done.  %CD%\%OUT%
echo  ============================================
dir /b "%OUT%"
echo.
endlocal
exit /b 0

:fail
echo.
echo  Build stopped. Nothing was shipped.
echo.
endlocal
exit /b 1

REM ---------------------------------------------------------------------------
REM :step <label> <apk|appbundle> <extra flags>
REM
REM Stops the daemon first, reports the free commit before and after, then
REM builds. The two numbers are here because when this fails it is almost always
REM the second one being small, and that is worth seeing in the log rather than
REM guessing at afterwards.
REM
REM Note the goto instead of a parenthesised `if errorlevel 1 (...)`: the label is
REM free text and cmd expands %~1 BEFORE it matches the closing bracket, so a
REM label containing a ")" ends the block early and the parser dies with
REM "failed. was unexpected at this time." after a build that actually succeeded.
REM ---------------------------------------------------------------------------
:step
echo.
echo  ---- Building %~1
call android\gradlew.bat --stop >nul 2>nul
call :freemem
call flutter build %~2 --release %~3 %STOREDEF% %DEFINES%
if errorlevel 1 goto :step_failed
echo        %~1 built.
exit /b 0

:step_failed
echo  [X] Build failed: %~1
call :freemem
exit /b 1

REM ---------------------------------------------------------------------------
REM :grab <built file> <name to keep it under>
REM
REM Loud when the file is not there. A silent `if exist ... copy` once left a
REM previous build's APK sitting in build\android looking like the current one,
REM which is the only way this script can lie.
REM ---------------------------------------------------------------------------
:grab
if not exist "%~1" (
    echo  [X] Built, but %~1 is not where it should be.
    exit /b 1
)
copy /y "%~1" "%~2" >nul
for %%f in ("%~2") do echo        kept %%~nxf  ^(%%~zf bytes^)
exit /b 0

:freemem
for /f %%m in ('powershell -NoProfile -Command "[int]((Get-CimInstance Win32_OperatingSystem).FreeVirtualMemory/1024)"') do echo        free commit: %%m MB
exit /b 0

REM ===========================================================================
REM Identical to the block in build_android.bat - see the comments there.
REM ===========================================================================
:read_secrets
set "DEFINES="
set "SECFILE=%CD%\secrets.properties"
if not exist "%SECFILE%" (
    echo  [!] No secrets.properties - building with the public default activation
    echo      secret. Fine for a test build, not for a buyer.
    exit /b 0
)
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%SECFILE%") do call :add_define "%%a" "%%b"
echo  secrets.properties applied.
exit /b 0

:add_define
set "K=%~1"
set "V=%~2"
if "%V%"=="" exit /b 0
if /i "%K%"=="activation_secret" set "DEFINES=!DEFINES! --dart-define=SITEBAHI_ACTIVATION_SECRET=%V%"
if /i "%K%"=="upi_vpa"           set "DEFINES=!DEFINES! --dart-define=SITEBAHI_UPI_VPA=%V%"
if /i "%K%"=="upi_name"          set "DEFINES=!DEFINES! --dart-define=SITEBAHI_UPI_NAME=%V%"
if /i "%K%"=="pay_url"           set "DEFINES=!DEFINES! --dart-define=SITEBAHI_PAY_URL=%V%"
if /i "%K%"=="events_url"        set "DEFINES=!DEFINES! --dart-define=SITEBAHI_EVENTS_URL=%V%"
if /i "%K%"=="backend_url" set "DEFINES=!DEFINES! --dart-define=SITEBAHI_BACKEND_URL=%V%"
exit /b 0
