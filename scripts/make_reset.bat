@echo off
REM ===========================================================================
REM SITEBAHI - password reset code.
REM
REM   scripts\make_reset.bat --email ramesh@example.com --days 1
REM
REM Double-click it and it asks for the address, which is how you will usually
REM run it - while the person who cannot get in is on the phone.
REM
REM WHY A CODE FROM YOU AND NOT AN EMAIL
REM The app has no mail server of its own, so it cannot send a code. Rather than
REM show "check your inbox" and leave somebody refreshing mail that nobody sent,
REM the Forgot password screen says the code comes from SITEBAHI - and this is
REM where it comes from.
REM
REM The code is EIGHT characters, signed with the same secret as the activation
REM codes and the coupons, and BOUND TO ONE EMAIL ADDRESS. Check the address
REM against what they signed up with: a code for the wrong address will not work
REM and they will ring back. It stops working at the end of the day you choose,
REM and one day is normally right.
REM
REM They use it in the app: Log in -> Forgot password -> their address -> this
REM code -> the new password they want. It works in flight mode, because the app
REM recomputes the signature instead of looking anything up.
REM
REM Nothing here talks to the internet and nothing is written to disk, so there is
REM no record of resets you have issued. Keep your own note.
REM ===========================================================================

setlocal
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  password reset code
echo  ============================================
echo.

REM ---- 1. Dart -------------------------------------------------------------
REM Plain `dart`, not `flutter`: lib\services\password_reset.dart imports only
REM dart:convert and crypto, deliberately, so this needs no Flutter build.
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
if not exist ".dart_tool\package_config.json" (
    echo  Fetching packages once ^(first run only^)...
    call flutter pub get || goto :fail
)

REM ---- 3. The signing secret ------------------------------------------------
call :read_secret
if not defined SECRET goto :fail

REM ---- 4. Mint -------------------------------------------------------------
REM Quoted so a secret containing a space or an "&" still arrives as one argument.
dart run "-DSITEBAHI_ACTIVATION_SECRET=%SECRET%" tool\mint_reset.dart %*
if errorlevel 1 goto :fail

endlocal
pause
exit /b 0

:fail
echo.
echo  No reset code was made.
echo.
endlocal
pause
exit /b 1

REM ===========================================================================
REM Read activation_secret out of secrets.properties. The same block as in
REM mint_code.bat and make_coupon.bat on purpose: one secret signs activation
REM codes, coupons and resets, so there is one file to keep safe. The three uses
REM are kept apart inside the signature, not by using different secrets.
REM ===========================================================================
:read_secret
set "SECRET="
set "SECFILE=%CD%\secrets.properties"
if not exist "%SECFILE%" (
    echo  [X] secrets.properties is missing from %CD%.
    echo.
    echo      That file holds the secret every reset code is signed with. It is
    echo      deliberately not in git. Your copy is in the backup beside the
    echo      keystore - see KEEP-THIS-SAFE\READ-ME-FIRST.md.
    echo.
    echo      Without it this script could only sign with the public default from
    echo      the source, and a reset code made with that is one any reader of the
    echo      repository can forge - a way into every account. So it refuses.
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
if /i not "%~1"=="activation_secret" exit /b 0
if "%~2"=="" exit /b 0
set "SECRET=%~2"
exit /b 0
