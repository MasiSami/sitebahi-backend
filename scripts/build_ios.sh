#!/usr/bin/env bash
# ===========================================================================
# SITEBAHI — Apple builds.  Requires a Mac; Xcode cannot be replaced.
#
#   ./scripts/build_ios.sh appstore   → signed .ipa for App Store / TestFlight,
#                                       and uploads it if API-key env vars are
#                                       set. This is the release path.
#   ./scripts/build_ios.sh adhoc      → .ipa for up to 100 registered devices.
#   ./scripts/build_ios.sh device     → install straight to a plugged-in iPhone
#                                       with a free Apple ID (expires in 7 days).
#   ./scripts/build_ios.sh mac        → macOS desktop build, no account needed.
#
# WHAT NEEDS MONEY
#   Publishing on the App Store, TestFlight and ad-hoc distribution all need an
#   Apple Developer Program membership (about ₹8,300 a year) in the publisher's
#   own name. `device` and `mac` do not.
#
# THE STORE DEFINE IS NOT COSMETIC
#   `appstore` builds with --dart-define=SITEBAHI_STORE=appstore, which makes
#   AppConfig.isStoreBuild true and removes the paid tier from the binary
#   altogether: /plans and /plans/checkout become an "everything included" page
#   and the upgrade row disappears. Apple requires every in-app unlock to be
#   sold through StoreKit, so an upload that still carried the UPI paywall would
#   be rejected under Guideline 3.1.1. Never upload an .ipa built without it.
#
# SIGNING IS NOT IN THE PROJECT FILE
#   ios/Runner.xcodeproj carries no DEVELOPMENT_TEAM on purpose, so this repo
#   cannot leak a team id and cannot go stale when a certificate is rotated.
#   Signing comes from the machine doing the build:
#     * on a Mac, open ios/Runner.xcworkspace once and pick your team under
#       Runner ▸ Signing & Capabilities (Automatically manage signing);
#     * on CI, the profile is installed and applied for you — see codemagic.yaml,
#       which runs `xcode-project use-profiles` before this script.
#
# UPLOADING WITHOUT A BROWSER
#   Set these three and the script uploads the .ipa itself (App Store Connect ▸
#   Users and Access ▸ Integrations ▸ App Store Connect API ▸ generate a key):
#     ASC_KEY_ID=XXXXXXXXXX
#     ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
#     ASC_KEY_P8=/path/to/AuthKey_XXXXXXXXXX.p8
#   Leave them unset and the .ipa is left on disk with instructions instead —
#   nothing is uploaded by accident.
#
# OTHER USEFUL ENVIRONMENT VARIABLES
#   SITEBAHI_BUILD_NUMBER   overrides the build number. Apple refuses a repeat,
#                           so CI normally passes the build counter here.
#   SITEBAHI_SKIP_TESTS=1   skip analyze+test (only for a re-run after they
#                           have already passed on the same commit).
# ===========================================================================

set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-appstore}"
[[ "$MODE" == "ipa" ]] && MODE="adhoc"   # the old name for the same thing

say()  { printf '\n  %s\n' "$*"; }
step() { printf '\n  [%s] %s\n' "$1" "$2"; }
fail() { printf '\n  [X] %s\n\n' "$*" >&2; exit 1; }

printf '\n  ============================================\n'
printf '   SITEBAHI  -  Apple build (%s)\n' "$MODE"
printf '  ============================================\n'

case "$MODE" in
  appstore|adhoc|device|mac) ;;
  *) fail "Unknown mode '$MODE'. Use one of: appstore | adhoc | device | mac" ;;
esac

[[ "$(uname -s)" == "Darwin" ]] || fail "Apple builds only work on macOS. There is no way around this — Xcode is required to sign and package, and it is macOS-only.

On Windows you can still build:
  scripts\\build_windows.bat
  scripts\\build_android.bat           (sideload APKs)
  scripts\\build_android.bat play      (the Play Store bundle)

For the App Store without owning a Mac, push to a branch and let the cloud Mac
run it: see codemagic.yaml in the repo root."

command -v flutter >/dev/null || fail "flutter is not on your PATH."
command -v xcodebuild >/dev/null || fail "Xcode is not installed. Get it from the Mac App Store, then run: sudo xcodebuild -license accept"

# The version, read from pubspec.yaml so filenames and messages match the build.
VER="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml | head -1)"
[[ -n "$VER" ]] || VER="1.0.0"

BUILD_ARGS=(--release)
# Only the appstore mode carries the store edition; a device or ad-hoc build is
# for the publisher's own testing and keeps the paid tier. The tests get the same
# define as the compiler, because AppConfig.store is a String.fromEnvironment:
# without it, the suite only ever exercises the direct edition, and the store
# guards (no price anywhere, checkout unreachable, everything unlocked) would go
# to Apple untested. test/store_build_test.dart asserts whichever edition it was
# compiled into, so with this set, the branches inside the .ipa are the branches
# that just passed.
STORE_DEFINE=()
[[ "$MODE" == "appstore" ]] && STORE_DEFINE=(--dart-define=SITEBAHI_STORE=appstore)
if [[ -n "${SITEBAHI_BUILD_NUMBER:-}" ]]; then
  BUILD_ARGS+=(--build-number="$SITEBAHI_BUILD_NUMBER")
fi
# Backend URL — same semantics as Android: optional, overrides nothing if unset.
if [[ -n "${SITEBAHI_BACKEND_URL:-}" ]]; then
  BUILD_ARGS+=(--dart-define="SITEBAHI_BACKEND_URL=${SITEBAHI_BACKEND_URL}")
fi

step 1 "Fetching packages..."
flutter pub get

if [[ "${SITEBAHI_SKIP_TESTS:-}" == "1" ]]; then
  step 2 "Skipping analyze and tests (SITEBAHI_SKIP_TESTS=1)."
else
  step 2 "Analysing..."
  flutter analyze
  step 3 "Running tests..."
  # One file at a time: several suites open a real SQLite database and override
  # the target platform, and in parallel they see each other's state.
  flutter test --concurrency=1 "${STORE_DEFINE[@]+"${STORE_DEFINE[@]}"}"
fi

# --------------------------------------------------------------------------
# Upload the finished .ipa, but only when a key is actually configured.
# --------------------------------------------------------------------------
upload_ipa() {
  local ipa="$1"
  if [[ -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" || -z "${ASC_KEY_P8:-}" ]]; then
    printf '\n  Not uploaded: no App Store Connect API key in the environment.\n'
    printf '  Two ways to send it:\n\n'
    printf '    a) Transporter (free, Mac App Store) — drag the .ipa in, Deliver.\n'
    printf '    b) set ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_P8 and run this again.\n\n'
    return 0
  fi
  [[ -f "$ASC_KEY_P8" ]] || fail "ASC_KEY_P8 points at a file that does not exist: $ASC_KEY_P8"

  # altool looks for the .p8 by key id in these directories and nowhere else.
  mkdir -p "$HOME/private_keys"
  cp "$ASC_KEY_P8" "$HOME/private_keys/AuthKey_${ASC_KEY_ID}.p8"

  say "Validating with App Store Connect..."
  xcrun altool --validate-app -f "$ipa" -t ios \
    --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
    || fail "App Store Connect rejected the build during validation. The message
above is Apple's own; the usual causes are a build number that has already been
used, a missing icon size, or an entitlement the profile does not grant."

  say "Uploading..."
  xcrun altool --upload-app -f "$ipa" -t ios \
    --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
    || fail "The upload failed. Nothing was published."

  # The key is a credential; do not leave a copy lying about on a shared runner.
  rm -f "$HOME/private_keys/AuthKey_${ASC_KEY_ID}.p8"

  printf '\n  Uploaded. It appears in App Store Connect ▸ TestFlight in 5-30\n'
  printf '  minutes, after Apple finishes processing. TestFlight testers can\n'
  printf '  have it immediately; the public listing still needs App Review.\n\n'
}

case "$MODE" in
  mac)
    step 4 "Building the macOS release..."
    flutter build macos "${BUILD_ARGS[@]}"
    OUT="build/macos/Build/Products/Release"
    step 5 "Done."
    printf '\n  %s/\n' "$PWD/$OUT"
    printf '\n  To share it: right-click SITEBAHI.app > Compress, and send the .zip.\n'
    printf '  An unsigned app shows a Gatekeeper warning on first open; the\n'
    printf '  recipient opens it with right-click > Open, once.\n\n'
    ;;

  device)
    step 4 "Checking for a connected iPhone..."
    flutter devices | grep -qi "ios" || fail "No iOS device found.

Plug in your iPhone, unlock it, and tap Trust. Then:
  1. open ios/Runner.xcworkspace
  2. Runner > Signing & Capabilities > Team: pick your free Apple ID
  3. change the Bundle Identifier to something unique, e.g. com.yourname.sitebahi
  4. run this script again"
    step 5 "Installing to the device..."
    flutter run --release
    printf '\n  Installed. Remember: a free Apple ID signature expires after 7 days.\n'
    printf '  Re-run this script to renew it. Your data is not lost when it does.\n\n'
    ;;

  adhoc)
    step 4 "Building an ad-hoc IPA..."
    # No --no-codesign: an unsigned IPA cannot be installed by anyone, so
    # producing one would only look like success.
    flutter build ipa "${BUILD_ARGS[@]}" --export-method ad-hoc || fail "The ad-hoc build failed.

Almost always this is signing. Open ios/Runner.xcworkspace, set your Team under
Runner > Signing & Capabilities, and make sure an ad-hoc provisioning profile
exists for com.sitebahi.sitebahi that lists the device you are installing to.

Without a paid Apple Developer account, use:
  ./scripts/build_ios.sh device
which installs to your own iPhone with a free Apple ID instead."
    say "Done."
    ls -1 build/ios/ipa/*.ipa 2>/dev/null || true
    printf '\n  Install it with Apple Configurator, or host the .ipa with a\n'
    printf '  manifest.plist for over-the-air install. Ad-hoc only works on the\n'
    printf '  devices registered in the profile, and expires with it.\n\n'
    ;;

  appstore)
    [[ -f ios/ExportOptions.plist ]] || fail "ios/ExportOptions.plist is missing. It should be in the repo; restore it."

    step 4 "Building the App Store IPA (store edition — no paid tier)..."
    flutter build ipa "${BUILD_ARGS[@]}" \
      --dart-define=SITEBAHI_STORE=appstore \
      --export-options-plist=ios/ExportOptions.plist \
      || fail "The App Store build failed.

If the error mentions signing or a provisioning profile: this mode needs a
DISTRIBUTION certificate and an App Store profile for com.sitebahi.sitebahi,
which a free Apple ID does not have. Check that the app record exists in App
Store Connect first — the profile cannot be created before the bundle id is
registered.

If the error is 'No profiles for com.sitebahi.sitebahi were found', open
ios/Runner.xcworkspace, pick the team, and let Xcode create one; then run this
again."

    IPA="$(ls -1t build/ios/ipa/*.ipa 2>/dev/null | head -1 || true)"
    [[ -n "$IPA" ]] || fail "The build reported success but produced no .ipa in build/ios/ipa/."
    printf '\n  %s  (%s)\n' "$IPA" "$(du -h "$IPA" | cut -f1)"

    step 5 "Uploading to App Store Connect..."
    upload_ipa "$IPA"

    printf '  Version %s. Next, in App Store Connect:\n' "$VER"
    printf '    1. TestFlight — check the build finished processing.\n'
    printf '    2. App Store ▸ iOS App — paste the text from store/appstore/listing.txt,\n'
    printf '       attach the 6.9-inch screenshots, fill App Privacy ("Data Not\n'
    printf '       Collected") and the Age Rating (all None, 4+).\n'
    printf '    3. App Review Information ▸ Notes — paste the reviewer notes from the\n'
    printf '       same file. They explain that any 10-digit number signs in, which is\n'
    printf '       what stops a "cannot log in" rejection.\n'
    printf '    4. Add for Review ▸ Submit.\n\n'
    ;;
esac
