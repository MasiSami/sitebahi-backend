@echo off
REM ===========================================================================
REM SITEBAHI - mint one Pro activation code.
REM
REM This is the owner's side of the offline purchase. A buyer pays by UPI, types
REM the 12-digit UTR into the app and taps "Send details"; the message they send
REM contains all four values this script asks for. You check the money really
REM arrived in your bank statement, run this, and send back the 8-character code.
REM
REM Double-click it and it asks for the four values one at a time. Or pass them:
REM
REM   scripts\mint_code.bat --account acc_7f2a --months 1 --utr 402512345678 --ref pay_9b31
REM
REM Nothing here talks to the internet and nothing is written to disk. The secret
REM that signs the code is read out of secrets.properties and handed to the Dart
REM tool; it is never printed, and it must be the SAME secret the buyer's build
REM was compiled with or the code will not open anything.
REM ===========================================================================

setlocal
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  activation code
echo  ============================================
echo.

REM ---- 1. Dart -------------------------------------------------------------
REM The tool runs under plain `dart`, not `flutter`, which is why
REM lib\services\activation.dart imports no Flutter. Dart ships inside Flutter,
REM so if flutter is on PATH dart is too - but say which one is missing.
where dart >nul 2>nul
if errorlevel 1 (
    echo  [X] dart was not found on your PATH.
    echo.
    echo      It comes with Flutter. If Flutter is installed, add its bin folder
    echo      to PATH - for this machine that is:
    echo        D:\development\flutter\bin
    echo      Otherwise: https://docs.flutter.dev/get-started/install/windows
    goto :fail
)

REM ---- 2. Package resolution ------------------------------------------------
REM `dart run` needs .dart_tool\package_config.json to resolve
REM package:sitebahi/services/activation.dart. It is there on any machine that
REM has built the app; a fresh clone has not got it yet.
if not exist ".dart_tool\package_config.json" (
    echo  Fetching packages once ^(first run only^)...
    call flutter pub get || goto :fail
)

REM ---- 3. The signing secret ------------------------------------------------
call :read_secret
if not defined SECRET goto :fail

REM ---- 4. Mint -------------------------------------------------------------
REM Quoted so a secret containing a space or an "&" still arrives as one
REM argument. The generated secrets are 64 alphanumeric characters, so this is
REM belt and braces - but a hand-edited one with a double quote in it would still
REM defeat cmd's quoting, and there is no reason to put one there.
dart run "-DSITEBAHI_ACTIVATION_SECRET=%SECRET%" tool\mint_activation_code.dart %*
if errorlevel 1 goto :fail

endlocal
pause
exit /b 0

:fail
echo.
echo  No code was produced.
echo.
endlocal
pause
exit /b 1

REM ===========================================================================
REM Pull activation_secret out of secrets.properties.
REM
REM Same parser as the build scripts, and for the same reasons: eol=# keeps the
REM long comment block in that file out of the values, and tokens=1,* with
REM delims== lets a secret contain "=" instead of being truncated at the first
REM one.
REM
REM Delayed expansion is deliberately NOT enabled anywhere in this script. With
REM it on, a "!" anywhere in the secret would be silently eaten as the value was
REM expanded, and the resulting code would be wrong in a way nothing on screen
REM could explain - the buyer would simply be told their code does not match.
REM ===========================================================================
:read_secret
set "SECRET="
set "SECFILE=%CD%\secrets.properties"
if not exist "%SECFILE%" (
    echo  [X] secrets.properties is missing from %CD%.
    echo.
    echo      That file holds the secret every activation code is derived from.
    echo      It is deliberately not in git. Your copy is in the backup beside
    echo      the keystore - see KEEP-THIS-SAFE\READ-ME-FIRST.md.
    echo.
    echo      Without it this script can only sign with the public default from
    echo      the source, and a code made with that is one any reader of the
    echo      repository can forge. So it refuses rather than issue one.
    exit /b 1
)
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%SECFILE%") do call :take "%%a" "%%b"
if not defined SECRET (
    echo  [X] secrets.properties has no activation_secret line with a value.
    echo      Expected a line reading:  activation_secret=^<64 characters^>
    exit /b 1
)
exit /b 0

:take
REM `call :label` shares the caller's variables, so SECRET set here survives the
REM return. The empty check matters: an activation_secret= with nothing after it
REM would otherwise mint codes signed with an empty string.
if /i not "%~1"=="activation_secret" exit /b 0
if "%~2"=="" exit /b 0
set "SECRET=%~2"
exit /b 0
