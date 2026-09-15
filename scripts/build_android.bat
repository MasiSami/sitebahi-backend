@echo off
REM ===========================================================================
REM SITEBAHI - build the Android release.
REM
REM Two editions come out of this one script, because they are not the same app
REM in the eyes of a store:
REM
REM   scripts\build_android.bat            <- the sideload edition (default)
REM   scripts\build_android.bat play       <- the Play Store edition
REM
REM SIDELOAD (default) produces, in build\android\:
REM
REM   SITEBAHI-<ver>-arm64.apk      <- give this to almost everyone (2019+ phones)
REM   SITEBAHI-<ver>-armeabi.apk    <- older 32-bit phones
REM   SITEBAHI-<ver>-x64.apk        <- emulators and a few tablets
REM   SITEBAHI-<ver>-universal.apk  <- works everywhere, ~2x the size
REM   SITEBAHI-<ver>.aab            <- not installable; built for completeness
REM
REM PLAY produces one file, SITEBAHI-<ver>-play.aab, built with
REM --dart-define=SITEBAHI_STORE=play. That define is not cosmetic: it is what
REM removes the paid tier from the build. Play requires every in-app unlock to
REM be sold through Play Billing, so a UPI paywall inside a Play upload is a
REM policy rejection, and AppConfig.isStoreBuild turns the whole plans and
REM checkout flow into an "everything included" page instead. Upload an AAB
REM built WITHOUT that define and the listing is at risk from the first review.
REM
REM Signing: put your key in android\key.properties (scripts\make_android_key.bat
REM does it for you). Without it the build still runs but is signed with the DEBUG
REM key - fine for testing your own phone, NOT fine to hand out, because the next
REM release will refuse to install over it. Play refuses a debug-signed upload
REM outright.
REM ===========================================================================

setlocal enabledelayedexpansion
cd /d "%~dp0.."

REM ---- Which edition -------------------------------------------------------
set "MODE=%~1"
if "%MODE%"=="" set "MODE=direct"
set "STOREDEF="
if /i "%MODE%"=="play" set "STOREDEF=--dart-define=SITEBAHI_STORE=play"
if /i not "%MODE%"=="play" if /i not "%MODE%"=="direct" (
    echo  [X] Unknown edition "%MODE%". Use no argument for the sideload build,
    echo      or:  scripts\build_android.bat play
    exit /b 1
)

echo.
echo  ============================================
echo   SITEBAHI  -  Android release build ^(%MODE%^)
echo  ============================================
echo.

where flutter >nul 2>nul
if errorlevel 1 (
    echo  [X] flutter was not found on your PATH.
    echo      Install it from https://docs.flutter.dev/get-started/install/windows
    goto :fail
)

REM ---- Android toolchain -----------------------------------------------------
REM Ask flutter rather than guessing at ANDROID_HOME. The SDK is often installed
REM on a different drive and registered with `flutter config --android-sdk`, in
REM which case no environment variable is set and everything still works.
echo  [1/6] Checking the Android toolchain...
set "DOC=%TEMP%\sitebahi_doctor_android.txt"
call flutter doctor >"%DOC%" 2>nul

findstr /C:"Unable to locate Android SDK" "%DOC%" >nul
if not errorlevel 1 (
    echo.
    echo  [X] No Android SDK found.
    echo.
    echo      Install Android Studio and open it once - the setup wizard
    echo      downloads the SDK for you:
    echo        https://developer.android.com/studio
    echo.
    echo      Short of space on C:? Point the wizard at another drive, e.g.
    echo      D:\Android\Sdk, then tell Flutter where it went:
    echo        flutter config --android-sdk D:\Android\Sdk
    echo.
    echo      Finally accept the licences:
    echo        flutter doctor --android-licenses
    goto :fail
)

findstr /C:"Android license status unknown" "%DOC%" >nul
if not errorlevel 1 (
    echo.
    echo  [X] The Android SDK licences have not been accepted yet.
    echo.
    echo      Run this once and answer y to each prompt:
    echo        flutter doctor --android-licenses
    goto :fail
)

findstr /C:"Android toolchain" "%DOC%" | findstr /C:"[X]" >nul
if not errorlevel 1 (
    echo.
    echo  [X] The Android toolchain is incomplete. flutter doctor says:
    echo.
    findstr /C:"Android" "%DOC%"
    echo.
    echo      Run `flutter doctor -v` for the full detail.
    goto :fail
)
echo        toolchain OK.

REM ---- Warn once, loudly, about the signing key -----------------------------
if not exist "android\key.properties" (
    echo.
    echo  ------------------------------------------------------------------
    echo   NOTE: android\key.properties is missing, so this build will be
    echo   signed with the DEBUG key.
    echo.
    echo   That is fine for testing on your own phone. It is NOT fine to
    echo   distribute: your next release would be signed differently and
    echo   Android would refuse to install it as an update.
    echo.
    echo   Fix it in one step:  scripts\make_android_key.bat
    echo  ------------------------------------------------------------------
    echo.
)

echo  [2/6] Fetching packages...
call flutter pub get || goto :fail

echo  [3/6] Analysing...
call flutter analyze || goto :fail

echo  [4/6] Running tests...
REM One file at a time: several suites open a real SQLite database and override
REM the target platform, and running those in parallel makes them see each
REM other's state.
REM
REM %STOREDEF% is passed to the tests too, not only to the compiler below. It has
REM to be: AppConfig.store is a String.fromEnvironment, so without the define the
REM suite only ever exercises the direct edition, and the six store guards - no
REM price row, no reachable checkout, everything unlocked - would ship to Google
REM untested. test\store_build_test.dart has an arm for each edition and asserts
REM whichever one it was compiled into, so with the define set, the branches that
REM go into this AAB are the branches that just passed.
call flutter test --concurrency=1 %STOREDEF% || goto :fail

echo  [5/6] Building...
call :read_secrets
if /i "%MODE%"=="play" (
    REM Play takes an app bundle and splits the ABIs itself, so the per-ABI APKs
    REM are pure waste here - and on a machine this tight on disk, three extra
    REM release builds are the difference between finishing and running out.
    echo        Building the Play app bundle ^(store edition, no paid tier^)...
    call flutter build appbundle --release %STOREDEF% %DEFINES% || goto :fail
) else (
    echo        Building per-ABI APKs ^(this takes a few minutes^)...
    call flutter build apk --release --split-per-abi %DEFINES% || goto :fail
    echo        Building the universal APK...
    call flutter build apk --release %DEFINES% || goto :fail
    echo        Building the app bundle...
    call flutter build appbundle --release %DEFINES% || goto :fail
)

REM ---- Collect the artefacts under one obvious name ------------------------
echo  [6/6] Collecting artefacts...

REM Read the version out of pubspec.yaml so the filenames match the release.
set "VER=1.0.0"
for /f "tokens=2 delims=: " %%v in ('findstr /b /c:"version:" pubspec.yaml') do (
    for /f "tokens=1 delims=+" %%w in ("%%v") do set "VER=%%w"
)

set "OUT=build\android"
if not exist "%OUT%" mkdir "%OUT%"
set "APKS=build\app\outputs\flutter-apk"
set "AAB=build\app\outputs\bundle\release\app-release.aab"

if /i "%MODE%"=="play" (
    if exist "%AAB%" copy /y "%AAB%" "%OUT%\SITEBAHI-%VER%-play.aab" >nul
) else (
    if exist "%APKS%\app-arm64-v8a-release.apk"   copy /y "%APKS%\app-arm64-v8a-release.apk"   "%OUT%\SITEBAHI-%VER%-arm64.apk" >nul
    if exist "%APKS%\app-armeabi-v7a-release.apk" copy /y "%APKS%\app-armeabi-v7a-release.apk" "%OUT%\SITEBAHI-%VER%-armeabi.apk" >nul
    if exist "%APKS%\app-x86_64-release.apk"      copy /y "%APKS%\app-x86_64-release.apk"      "%OUT%\SITEBAHI-%VER%-x64.apk" >nul
    if exist "%APKS%\app-release.apk"             copy /y "%APKS%\app-release.apk"             "%OUT%\SITEBAHI-%VER%-universal.apk" >nul
    if exist "%AAB%" copy /y "%AAB%" "%OUT%\SITEBAHI-%VER%.aab" >nul
)

echo.
echo  ============================================
echo   Done.
echo  ============================================
echo   %CD%\%OUT%
echo.
dir /b "%OUT%"
echo.
if /i "%MODE%"=="play" (
    echo   Upload SITEBAHI-%VER%-play.aab in Play Console:
    echo     Test and release ^> Production ^(or Internal testing^) ^> Create new release
    echo.
    echo   Every release needs a NEW versionCode. Bump the +number after the
    echo   version in pubspec.yaml; Play rejects a repeat.
    echo.
    echo   The listing text, Data safety and App content answers are in store\play\.
    goto :done
)
echo   To install on a connected phone:
echo     flutter install --release
echo   Or copy SITEBAHI-%VER%-arm64.apk to the phone and open it
echo   ^(the phone will ask permission to install from this source^).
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
REM Kept identical to the block in build_windows.bat on purpose. The activation
REM secret has to match across platforms: a buyer who pays on a phone and
REM installs on a PC uses one code on both, so two secrets would look like a
REM broken app rather than a build mistake.
REM
REM A missing file is not an error - a fresh clone still builds, using the
REM compiled-in defaults, and says so. An empty value is skipped, because an
REM empty --dart-define does not fall back to the default: it overrides it with
REM "", which would sign every activation code with nothing at all.
REM
REM eol=# keeps that file's comments out of the values; tokens=1,* delims== means
REM a secret containing "=" survives intact.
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
