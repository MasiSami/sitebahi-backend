@echo off
REM ===========================================================================
REM SITEBAHI - make one discount coupon.
REM
REM   scripts\make_coupon.bat --email ramesh@example.com --percent 30 --days 30
REM
REM Double-click it and it asks for the three values one at a time, which is how
REM you will usually run it - in the middle of the conversation with the person
REM asking for the discount.
REM
REM WHY THIS EXISTS INSTEAD OF A LIST OF COUPONS IN THE APP
REM The app used to ship four coupons as rows in every install: SITEBAHI20,
REM SITEBAHI50, SITEBAHI100 and WELCOME20. Anyone who typed the name of the app
REM followed by 100 got the paid tier for nothing - and because a 100% discount
REM makes the price zero, no money moves and no UTR exists, so the owner would
REM never even learn it had happened. Schema v5 takes them out.
REM
REM A minted code cannot be guessed, because there is no list to guess against:
REM twelve characters carry the percentage, the last valid day and a signature
REM over both plus the recipient's email address, and the app recomputes the
REM signature instead of looking anything up. That is also why it works with the
REM phone in flight mode.
REM
REM IT IS TIED TO ONE EMAIL ADDRESS, so forwarding it to a friend gets the friend
REM a refusal. Use the address that person signs in with. Get it wrong by one
REM character and the code simply will not work for them.
REM
REM Nothing here talks to the internet and nothing is written to disk - so there
REM is no list of coupons you have issued. Keep your own note of who got what.
REM ===========================================================================

setlocal
cd /d "%~dp0.."

echo.
echo  ============================================
echo   SITEBAHI  -  discount coupon
echo  ============================================
echo.

REM ---- 1. Dart -------------------------------------------------------------
REM Runs under plain `dart`, not `flutter`: lib\services\coupon_mint.dart imports
REM only dart:convert and crypto, deliberately, so the owner's tooling does not
REM need a Flutter build to run.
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
dart run "-DSITEBAHI_ACTIVATION_SECRET=%SECRET%" tool\mint_coupon.dart %*
if errorlevel 1 goto :fail

endlocal
pause
exit /b 0

:fail
echo.
echo  No coupon was made.
echo.
endlocal
pause
exit /b 1

REM ===========================================================================
REM Read activation_secret out of secrets.properties. Identical to the block in
REM mint_code.bat on purpose: one secret signs both the activation codes and the
REM coupons, so there is only one file to keep safe. The two uses are kept apart
REM inside the signature, not by using different secrets.
REM ===========================================================================
:read_secret
set "SECRET="
set "SECFILE=%CD%\secrets.properties"
if not exist "%SECFILE%" (
    echo  [X] secrets.properties is missing from %CD%.
    echo.
    echo      That file holds the secret every coupon is signed with. It is
    echo      deliberately not in git. Your copy is in the backup beside the
    echo      keystore - see KEEP-THIS-SAFE\READ-ME-FIRST.md.
    echo.
    echo      Without it this script could only sign with the public default from
    echo      the source, and a coupon made with that is one any reader of the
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
if /i not "%~1"=="activation_secret" exit /b 0
if "%~2"=="" exit /b 0
set "SECRET=%~2"
exit /b 0
