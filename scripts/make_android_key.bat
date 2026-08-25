@echo off
REM ===========================================================================
REM SITEBAHI - create the Android signing key, once.
REM
REM Run this ONE TIME, before the first release you hand to anyone. It creates:
REM
REM   android\sitebahi-release.jks   the key itself
REM   android\key.properties         where Gradle reads it from
REM
REM Both are already in .gitignore and must never be committed or shared.
REM
REM *** BACK UP THE .jks FILE AND ITS PASSWORD SOMEWHERE SAFE. ***
REM
REM If you lose them, you cannot ever ship an update that installs over the
REM copies people already have. Android identifies an app by its signature, so a
REM new key means a different app: every user would have to uninstall first.
REM There is no recovery, no reset, and nobody who can help. Two places, offline.
REM
REM Usage:  make_android_key.bat  [path\to\keytool.exe]
REM The path is only needed if the script cannot find keytool by itself.
REM ===========================================================================

setlocal enabledelayedexpansion
cd /d "%~dp0..\android"

echo.
echo  ============================================
echo   SITEBAHI  -  create the release signing key
echo  ============================================
echo.

REM ---- Never overwrite an existing key. ------------------------------------
if exist "sitebahi-release.jks" (
    echo  A key already exists:  %CD%\sitebahi-release.jks
    echo.
    echo  Refusing to overwrite it. If it were replaced, every update you ship
    echo  from now on would fail to install over the current version.
    echo.
    echo  If you genuinely want a fresh key, rename the old file yourself first.
    goto :done
)

REM ---- Find keytool --------------------------------------------------------
REM It ships with any JDK. Android Studio bundles one, but the studio can be
REM installed on any drive, so guessing at Program Files is not enough.
set "KEYTOOL=%~1"
if not "%KEYTOOL%"=="" (
    if not exist "%KEYTOOL%" (
        echo  [X] The path you passed does not exist: %KEYTOOL%
        goto :fail
    )
)

if "%KEYTOOL%"=="" (
    where keytool >nul 2>nul && set "KEYTOOL=keytool"
)
if "%KEYTOOL%"=="" if not "%JAVA_HOME%"=="" (
    if exist "%JAVA_HOME%\bin\keytool.exe" set "KEYTOOL=%JAVA_HOME%\bin\keytool.exe"
)
if "%KEYTOOL%"=="" (
    for %%d in (
        "%ProgramFiles%\Android\Android Studio\jbr\bin\keytool.exe"
        "%ProgramFiles%\Android\Android Studio\jre\bin\keytool.exe"
        "%LOCALAPPDATA%\Programs\Android Studio\jbr\bin\keytool.exe"
        "C:\Android\Android Studio\jbr\bin\keytool.exe"
        "D:\Android\Android Studio\jbr\bin\keytool.exe"
        "D:\Program Files\Android\Android Studio\jbr\bin\keytool.exe"
        "E:\Android\Android Studio\jbr\bin\keytool.exe"
    ) do (
        if exist %%d if "!KEYTOOL!"=="" set "KEYTOOL=%%~d"
    )
)

REM Last resort: ask Java itself where it lives.
if "%KEYTOOL%"=="" (
    for /f "delims=" %%j in ('where java 2^>nul') do (
        if "!KEYTOOL!"=="" (
            for %%p in ("%%~dpj.") do (
                if exist "%%~dpp\bin\keytool.exe" set "KEYTOOL=%%~dpp\bin\keytool.exe"
            )
            if exist "%%~dpjkeytool.exe" set "KEYTOOL=%%~dpjkeytool.exe"
        )
    )
)

if "%KEYTOOL%"=="" (
    echo  [X] keytool was not found.
    echo.
    echo      It ships with every JDK. Easiest source is Android Studio, which
    echo      bundles one at:
    echo        ^<studio folder^>\jbr\bin\keytool.exe
    echo.
    echo      If you know where it is, pass it in:
    echo        scripts\make_android_key.bat "D:\Android\Android Studio\jbr\bin\keytool.exe"
    goto :fail
)

echo  Using: %KEYTOOL%
echo.
echo  You will be asked for a password. Pick something you can retrieve later
echo  and write it down - there is no way to recover it.
echo.
echo  The name/organisation questions after that can be anything; they only
echo  appear inside the certificate, never to your users.
echo.

"%KEYTOOL%" -genkeypair -v ^
  -keystore sitebahi-release.jks ^
  -alias sitebahi ^
  -keyalg RSA -keysize 2048 ^
  -validity 10950 ^
  -storetype JKS
if errorlevel 1 goto :fail

if not exist "sitebahi-release.jks" (
    echo  [X] The key was not created.
    goto :fail
)

REM ---- Write key.properties pointing at it. --------------------------------
REM Forward slashes: Gradle reads this as a Java properties file, where a
REM backslash starts an escape sequence.
set "JKSPATH=%CD%\sitebahi-release.jks"
set "JKSPATH=%JKSPATH:\=/%"

echo.
echo  Now the same password once more, so it can be written into key.properties
echo  ^(Gradle needs it there to sign without stopping to ask^).
echo.
set /p "PW=Password you just chose: "

> key.properties echo storeFile=%JKSPATH%
>> key.properties echo storePassword=%PW%
>> key.properties echo keyAlias=sitebahi
>> key.properties echo keyPassword=%PW%

echo.
echo  ============================================
echo   Done.
echo  ============================================
echo    %CD%\sitebahi-release.jks
echo    %CD%\key.properties
echo.
echo   Neither file is tracked by git. Back BOTH up now, offline, in two places.
echo   Then build:   scripts\build_android.bat
echo.
goto :done

:fail
echo.
echo  Stopped. No key was created.
echo.
endlocal
pause
exit /b 1

:done
endlocal
pause
exit /b 0
