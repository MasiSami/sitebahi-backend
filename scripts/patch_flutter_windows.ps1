# Re-applies SITEBAHI's local patch to Flutter's Windows toolchain detection.
#
# Why this exists
# ---------------
# `flutter build windows` refuses to start unless it can find a Visual Studio
# installation, and it looks for one with vswhere.exe. vswhere can only report
# installations the Visual Studio Installer still holds metadata for, under
# %ProgramData%\Microsoft\VisualStudio\Packages. That same folder is the
# multi-gigabyte download cache, so a disk cleanup — or installing with
# --nocache — deletes the instance records and leaves a complete, working MSVC
# toolchain that vswhere no longer reports. Flutter then says "Unable to find
# suitable Visual Studio toolchain" about a compiler that is sitting right there.
#
# The patch adds an override: when FLUTTER_WINDOWS_VS_PATH is set and that folder
# really contains VC\Tools\MSVC, Flutter trusts it.
#
# The patch lives in Flutter's own source tree, so `flutter upgrade` and
# `flutter channel` wipe it. Run this again afterwards. It is idempotent —
# running it twice is a no-op and says so.
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\patch_flutter_windows.ps1
#         powershell ... -FlutterRoot D:\development\flutter
[CmdletBinding()]
param(
  # Defaults to the Flutter that `flutter` resolves to on PATH.
  [string]$FlutterRoot = ''
)

$ErrorActionPreference = 'Stop'

function Fail($msg) { Write-Host "  [X] $msg" -ForegroundColor Red; exit 1 }

# ---- locate the Flutter checkout -------------------------------------------
if (-not $FlutterRoot) {
  $cmd = Get-Command flutter -ErrorAction SilentlyContinue
  if (-not $cmd) { Fail "flutter is not on PATH. Pass -FlutterRoot instead." }
  # flutter/bin/flutter.bat -> flutter
  $FlutterRoot = Split-Path (Split-Path $cmd.Source -Parent) -Parent
}

$target = Join-Path $FlutterRoot 'packages\flutter_tools\lib\src\windows\visual_studio.dart'
if (-not (Test-Path $target)) { Fail "Not a Flutter checkout: $target is missing." }

Write-Host "  Flutter: $FlutterRoot"

$source = Get-Content $target -Raw

# ---- already patched? -------------------------------------------------------
if ($source -match 'LOCAL PATCH \(SITEBAHI\)') {
  Write-Host "  [=] Already patched. Nothing to do." -ForegroundColor Green
  exit 0
}

# ---- find the insertion point ----------------------------------------------
# The override has to be the first thing this getter does, so it wins before
# vswhere is consulted at all.
$anchor = 'late final VswhereDetails? _bestVisualStudioDetails = () {'
if (-not $source.Contains($anchor)) {
  Fail @"
Could not find the line this patch attaches to:
    $anchor
Flutter has changed that code. Patch it by hand, or work without the override by
installing Visual Studio so that vswhere.exe reports it.
"@
}

$patch = @'

    // LOCAL PATCH (SITEBAHI): trust an explicit toolchain path when one is given.
    //
    // vswhere.exe can only report installations the Visual Studio Installer still
    // has metadata for, under %ProgramData%\Microsoft\VisualStudio\Packages. That
    // folder is also the multi-gigabyte payload cache, so a disk cleanup can
    // delete it and take the instance records with it — leaving a complete,
    // working MSVC toolchain that vswhere no longer reports. This override says
    // "the toolchain is here", and is validated by looking for the compiler.
    final vsPathOverride = _platform.environment['FLUTTER_WINDOWS_VS_PATH']?.trim();
    if (vsPathOverride != null && vsPathOverride.isNotEmpty) {
      final Directory msvcDir = _fileSystem
          .directory(vsPathOverride)
          .childDirectory('VC')
          .childDirectory('Tools')
          .childDirectory('MSVC');
      if (msvcDir.existsSync()) {
        final version = _platform.environment['FLUTTER_WINDOWS_VS_VERSION']?.trim();
        return VswhereDetails(
          meetsRequirements: true,
          installationPath: vsPathOverride,
          displayName: 'Visual Studio Build Tools (FLUTTER_WINDOWS_VS_PATH)',
          fullVersion: version == null || version.isEmpty ? '17.0.0' : version,
          isComplete: true,
          isLaunchable: true,
          isRebootRequired: false,
          isPrerelease: false,
          catalogDisplayVersion: version,
          msvcVersion: _findMsvcVersion(<Map<String, dynamic>>[
            <String, dynamic>{'installationPath': vsPathOverride},
          ]),
        );
      }
    }
'@

# ---- back up once, then patch ----------------------------------------------
$backup = "$target.sitebahi-orig"
if (-not (Test-Path $backup)) { Copy-Item $target $backup }

$patched = $source.Replace($anchor, $anchor + $patch)
# UTF-8 without a BOM: the patch text contains an em dash, and the Dart analyzer
# reads these files as UTF-8. A BOM here is tolerated but pointless noise.
[IO.File]::WriteAllText($target, $patched, (New-Object Text.UTF8Encoding $false))

# ---- force the tool to recompile -------------------------------------------
# `flutter` runs a precompiled snapshot of flutter_tools and decides whether to
# rebuild it by comparing a stamp against the git revision — not by looking at
# the source. Edit the source without clearing the stamp and the old snapshot
# keeps running, so the patch appears to do nothing at all.
foreach ($f in @('flutter_tools.stamp', 'flutter_tools.snapshot')) {
  $p = Join-Path $FlutterRoot "bin\cache\$f"
  if (Test-Path $p) { Remove-Item $p -Force; Write-Host "  cleared bin\cache\$f" }
}

Write-Host "  [OK] Patched $target" -ForegroundColor Green
Write-Host "       Original kept at $backup"
Write-Host ""
Write-Host "  The next flutter command will recompile the tool (once, ~30s)."
Write-Host "  Now set the toolchain path, e.g.:"
Write-Host "    set FLUTTER_WINDOWS_VS_PATH=D:\BuildTools"
Write-Host "    set FLUTTER_WINDOWS_VS_VERSION=17.14.36301.6"
Write-Host "  scripts\build_windows.bat does both for you."
exit 0
