#!/usr/bin/env bash
# ===========================================================================
# SITEBAHI — build for iOS / macOS.  Requires a Mac; Xcode cannot be replaced.
#
# SITEBAHI is not going on the App Store, and Apple has no equivalent of
# Android's "install from this source" switch. So on iPhone there are exactly
# three honest ways to install it, and this script covers the ones that do not
# need a paid account:
#
#   1. Free Apple ID + Xcode  — install straight to your own iPhone over USB.
#      The build expires after 7 days and must be re-installed. Free.
#      ./build_ios.sh device
#
#   2. Apple Developer Program (₹8,000/yr) + ad-hoc IPA — an .ipa you can hand
#      to up to 100 registered devices, valid a year.
#      ./build_ios.sh ipa
#
#   3. TestFlight — up to 10,000 testers, needs the same paid account and a
#      review pass. Out of scope for a script; use Xcode > Organizer.
#
# macOS desktop has no such restriction:
#      ./build_ios.sh mac      → build/macos/Build/Products/Release/
# ===========================================================================

set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-ipa}"

say()  { printf '\n  %s\n' "$*"; }
fail() { printf '\n  [X] %s\n\n' "$*" >&2; exit 1; }

printf '\n  ============================================\n'
printf '   SITEBAHI  -  Apple build (%s)\n' "$MODE"
printf '  ============================================\n'

[[ "$(uname -s)" == "Darwin" ]] || fail "Apple builds only work on macOS. There is no way around this — Xcode is required to sign and package, and it is macOS-only.

On Windows you can still build:
  scripts\\build_windows.bat
  scripts\\build_android.bat"

command -v flutter >/dev/null || fail "flutter is not on your PATH."
command -v xcodebuild >/dev/null || fail "Xcode is not installed. Get it from the Mac App Store, then run: sudo xcodebuild -license accept"

say "[1/5] Fetching packages..."
flutter pub get

say "[2/5] Analysing..."
flutter analyze

say "[3/5] Running tests..."
flutter test

case "$MODE" in
  mac)
    say "[4/5] Building the macOS release..."
    flutter build macos --release
    OUT="build/macos/Build/Products/Release"
    say "[5/5] Done."
    printf '\n  %s/\n' "$PWD/$OUT"
    printf '\n  To share it: right-click SITEBAHI.app > Compress, and send the .zip.\n'
    printf '  An unsigned app shows a Gatekeeper warning on first open; the\n'
    printf '  recipient opens it with right-click > Open, once.\n\n'
    ;;

  device)
    say "[4/5] Checking for a connected iPhone..."
    flutter devices | grep -qi "ios" || fail "No iOS device found.

Plug in your iPhone, unlock it, and tap Trust. Then:
  1. open ios/Runner.xcworkspace
  2. Runner > Signing & Capabilities > Team: pick your free Apple ID
  3. change the Bundle Identifier to something unique, e.g. com.yourname.sitebahi
  4. run this script again"
    say "[5/5] Installing to the device..."
    flutter run --release
    printf '\n  Installed. Remember: a free Apple ID signature expires after 7 days.\n'
    printf '  Re-run this script to renew it. Your data is not lost when it does.\n\n'
    ;;

  ipa)
    say "[4/5] Building the IPA..."
    # No --no-codesign here: an unsigned IPA cannot be installed by anyone, so
    # producing one would only look like success.
    flutter build ipa --release || fail "The IPA build failed.

Almost always this is signing. Open ios/Runner.xcworkspace, set your Team under
Runner > Signing & Capabilities, and make sure an ad-hoc or development
provisioning profile exists for the bundle id.

If you do not have a paid Apple Developer account, use:
  ./scripts/build_ios.sh device
which installs to your own iPhone with a free Apple ID instead."
    OUT="build/ios/ipa"
    say "[5/5] Done."
    printf '\n  %s/\n' "$PWD/$OUT"
    ls -1 "$OUT" 2>/dev/null || true
    printf '\n  Distribute the .ipa with Apple Configurator, or upload it to\n'
    printf '  TestFlight from Xcode > Organizer.\n\n'
    ;;

  *)
    fail "Unknown mode '$MODE'. Use one of: device | ipa | mac"
    ;;
esac
