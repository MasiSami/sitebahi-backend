# SITEBAHI

**Know Every Site. Control Every Rupee.**

A construction-site register and money tracker for contractors and site engineers.
One app for every site you run: who worked today, what was bought, what it cost,
what has been billed, what is still owed, and what is actually left as profit.

Runs on **Android**, **iPhone**, **Windows**, **macOS** and **Linux** from a single
Flutter/Dart codebase. Everything is stored in a local SQLite database on the
device — the app works with no signal at all, which is the normal condition on a
site.

Not on the Play Store or the App Store. It is **sideloaded**: you build it and
install it yourself. [Install](#install) explains how, per platform.

---

## Contents

- [What it does](#what-it-does)
- [Plans](#plans)
- [Install](#install)
  - [Windows](#windows)
  - [Android](#android)
  - [iPhone / iPad](#iphone--ipad)
  - [macOS and Linux](#macos-and-linux)
- [Build it yourself](#build-it-yourself)
- [Signing the Android release](#signing-the-android-release)
- [Payment setup](#payment-setup)
- [Sign-in setup](#sign-in-setup)
- [Where your data lives](#where-your-data-lives)
- [Project layout](#project-layout)
- [Development](#development)
- [Known limits](#known-limits)

---

## What it does

**Sites** — a card per site with a live/paused dot, city, investment, profit and
start date. Search by name from the home screen.

**Days** — every site is a numbered list of days plus a **TOTAL** row. Open a day
to see that day's spend; open TOTAL to see the same layout with cumulative
figures. Add or edit any day and the total re-computes in the same database
transaction, so the two can never disagree.

**Day entries** — labour, material, machinery, fuel, transport, management,
other, and money received. Any number of line items of any type: *metal nails
₹5,000*, *cement ₹1,00,000*, and keep going. Qty × rate, or a flat amount.

**Attendance** — mark the whole crew for a day in one pass, with ½ day / full /
overtime and a per-day rate override. Each mark is tagged to a named worker, so
the Labour ledger shows what each person has earned and been paid.

**The rest of the site record** — Labour, Materials & Stock, Machinery & Fuel,
Work Items (BOQ) & Progress, Measurement Book, RA Bills, Payments, Issues &
Tasks, Photos & Documents.

**Calculation** — a catalogue of real calculators, not a phone calculator: unit
conversions, geometry and areas, concrete and mix design, brickwork, plaster,
tiles, paint, steel weight and bar bending, excavation, labour output, fuel,
rate analysis, and a custom formula builder. Every one of them works with a
**PC keyboard, a phone keyboard, or a mouse** — full desktop keyboard shortcuts,
Enter to compute, Tab between fields, and a keypad for touch.

**Reports** — Daily, Site, Labour, Material, Inventory, Machinery, Fuel, Expense,
Measurement, Billing, Payment, Outstanding, Profit and Completion, exported as
real **PDF** and **Excel (.xlsx)** files. Plus a site-history Excel export for a
year, a month, or any date range you choose.

**Also** low-stock, delay, abnormal-expense and outstanding-payment alerts;
backup and restore; a recycle bin; and multi-site company configuration.

---

## Plans

| | Free | Pro |
|---|---|---|
| Sites | 2 live sites | Unlimited |
| Calculators | Basic Calculator + Rectangle Area | All of them, plus the custom formula builder |
| Days, entries, attendance | ✅ Unlimited | ✅ Unlimited |
| Reports, PDF/Excel export | — | ✅ |
| RA Bills & Payments | — | ✅ |
| Inventory, Measurement Book, Documents | — | ✅ |
| Alerts, Backup & Restore | — | ✅ |
| **Price** | **₹0** | **₹3,999 / month** |

A 3-day Pro trial can be started once from the paywall. Coupons of 20%, 50% and
100% are supported; each can be redeemed once. A 100% coupon brings the payable
amount to ₹0 and completes without contacting any payment gateway.

Pro stops the moment it expires. There is no grace period and no silent renewal —
the app returns to Free until a new payment is confirmed.

---

## Install

### Windows

Two ways, both fine:

**Installer** — run `SITEBAHI-1.0.0-windows-x64-setup.exe`. It installs for the
current user, so it needs **no administrator rights**. Windows SmartScreen will
warn that the publisher is unknown, because the installer is not code-signed
(a certificate costs money and SITEBAHI is free). Click **More info → Run
anyway**.

**Portable** — unzip the `Release` folder anywhere, even a USB stick, and run
`sitebahi.exe`. Nothing is written outside the folder except your data.

Requires Windows 10 or newer, 64-bit.

### Android

1. Copy **`SITEBAHI-1.0.0-arm64.apk`** to the phone (or download it there).
   Almost every phone from 2019 onwards is `arm64`. If it refuses to install,
   use the `universal` APK instead.
2. Open the file. Android asks *"install unknown apps from this source?"* —
   allow it for your file manager or browser. This is the normal sideload
   prompt; it is asked because the app is not from the Play Store.
3. Play Protect may show *"unsafe app blocked"*. Tap **More details → Install
   anyway**. It says this about every app it has not seen before.

Requires Android 7.0 (Nougat) or newer.

### iPhone / iPad

Apple has no equivalent of Android's sideload switch, so there are only three
honest options:

| Method | Cost | Lasts | Notes |
|---|---|---|---|
| **Xcode + free Apple ID** | Free | **7 days**, then re-install | Needs a Mac and a USB cable. Your data survives the re-install. |
| **Ad-hoc `.ipa`** | ₹8,000/yr (Apple Developer Program) | 1 year | Up to 100 devices, each registered by UDID. |
| **TestFlight** | Same ₹8,000/yr | 90 days per build | Up to 10,000 testers, needs an Apple review pass. |

`scripts/build_ios.sh device` does the first; `scripts/build_ios.sh ipa` does the
second. Both require macOS.

### macOS and Linux

`scripts/build_ios.sh mac` produces `SITEBAHI.app`. Because it is unsigned,
macOS blocks the first launch — open it once with **right-click → Open**.

Linux: `flutter build linux --release`. You will need
`libsqlite3-dev` and the usual GTK dev packages.

---

## Build it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.22 or newer
(Dart 3.4+).

```bash
flutter pub get
flutter run
```

Then, for a release build, from the project root:

| Target | Command |
|---|---|
| Windows exe + installer | `scripts\build_windows.bat` |
| Android APKs + AAB | `scripts\build_android.bat` |
| iPhone (on a Mac) | `./scripts/build_ios.sh device` |
| iOS `.ipa` (on a Mac) | `./scripts/build_ios.sh ipa` |
| macOS app | `./scripts/build_ios.sh mac` |

Each script checks its toolchain first and explains what is missing rather than
dumping a compiler error, and each runs `flutter analyze` and `flutter test`
before it builds — a release that does not pass those does not get made.

### Windows prerequisites

A C++ compiler, CMake and the Windows SDK. The route that actually works is
**Build Tools 2022** — the compiler on its own, no IDE — from
[aka.ms/vs/17/release/vs_BuildTools.exe](https://aka.ms/vs/17/release/vs_BuildTools.exe),
run as administrator:

```bash
vs_BuildTools.exe --installPath D:\BuildTools --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --quiet --norestart --nocache --wait
```

About 3.5 GB, and it can live on any drive.

Two traps, both of which cost real time here:

- **Ask for the workload, not the components.** Flutter checks with
  `vswhere -requires Microsoft.VisualStudio.Workload.VCTools`, and that id is
  only recorded when `VCTools` is installed *as a workload*. Adding
  `VC.Tools.x86.x64` and `VC.CMake.Project` individually puts every file in
  place — `cl.exe`, `cmake.exe`, the SDK headers — and `flutter doctor` still
  reports "missing necessary components", because it never looks at the files.
- **Do not try to add C++ to an existing Visual Studio 2019.**
  `vs_installer modify --add ...` on 16.11 (installer 3.8.2122) exits 87
  (`ERROR_INVALID_PARAMETER`) in six seconds, changes nothing, and writes no log.

The installer step also needs [Inno Setup 6](https://jrsoftware.org/isdl.php).
Without it the portable folder is still built.

**Developer Mode must be on**, for Android builds as much as Windows ones.
Flutter creates symlinks for any app that uses plugins, and without it
`flutter pub get` stops at *"Building with plugins requires symlink support"* and
no build of any kind can start. `start ms-settings:developers`, or as
administrator:

```bash
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" /v AllowDevelopmentWithoutDevLicense /t REG_DWORD /d 1 /f
```

### Android prerequisites

The SDK, which does **not** require Android Studio. The command-line tools are
155 MB against roughly 4 GB, and carry everything a build needs:

```bash
flutter config --android-sdk D:\Android\Sdk
sdkmanager --sdk_root=D:\Android\Sdk "platform-tools" "platforms;android-36" "build-tools;36.0.0"
flutter doctor --android-licenses
```

A JDK 17 is also needed — `sdkmanager` rejects Java 24 — and `JAVA_HOME` must
point at it.

### Building on a machine with 8 GB of RAM

`android/gradle.properties` is already tuned for one, and the comments there
explain each value. Two are load-bearing:

- `org.gradle.jvmargs=-Xmx3G`. The Flutter template's `-Xmx8G` cannot even
  start: the JVM reserves the full 12 GB of address space up front.
- `kotlin.incremental=false`. With it on, `assembleRelease` died 17 minutes in
  on `:image_picker_android:compileReleaseKotlin` — *"Could not close
  incremental caches"* — with free memory at 0.66 GB. Incremental compilation
  only speeds up a *second* compile, which a release build never does.

Also: **do not run a build through Task Scheduler.** It kills the Gradle process
tree partway through with `0xC000013A`, which looks exactly like a crash and
took two failed attempts to identify. Launch it as a detached process instead.


---

## Signing the Android release

Android identifies an app by its signing key. An update signed with a different
key **will not install** over the copy people already have — they would have to
uninstall first. So the key is created once and kept forever.

```bash
scripts\make_android_key.bat
```

That writes `android/sitebahi-release.jks` and `android/key.properties`. Both are
git-ignored and must never be committed or shared.

> **Back up the `.jks` file and its password, offline, in two places.** If you
> lose them there is no recovery and nobody who can help — every future update
> becomes a fresh install.

Without `key.properties` the release build still runs, but it is signed with the
debug key and prints a warning. That build is fine for testing on your own phone
and must not be handed out.

---

## Payment setup

Pro is charged through UPI or a card. **UPI already works out of the box** — the
build ships with the publisher's UPI id (`samimasi5088@okaxis`) baked in, so money
reaches that bank account directly with no gateway and no commission. The payer
sees **Saami Masi** on their confirmation screen, because UPI always shows the
name the *bank* has registered against the id; no app can change that, in either
direction. Nothing else is needed to start collecting.

**Where the money goes is not a setting.** There is no Payment-setup screen in the
app, on purpose, for two reasons:

- It would show the publisher's UPI id and bank name to every single user, which
  is nobody's business but the publisher's.
- If a user could *edit* it, they could redirect it to their own handle, pay
  themselves ₹1, submit that reference and be granted Pro — offline confirmation
  can only verify that a reference was entered, not who received the money.

So the destination is compiled in, and a build points somewhere else like this:

```bash
flutter build apk --release \
  --dart-define=SITEBAHI_UPI_VPA=other@bank \
  --dart-define=SITEBAHI_UPI_NAME="Your Firm" \
  --dart-define=SITEBAHI_RZP_KEY_ID=rzp_live_xxxxxxxx
```

- `SITEBAHI_UPI_VPA` — where the money lands. Any UPI id works: GPay, PhonePe,
  Paytm, or a bank handle.
- `SITEBAHI_UPI_NAME` — a hint sent to the payer's UPI app. Most apps ignore it
  in favour of the bank's registered name, so treat it as cosmetic. If a
  different name must appear, that means a different UPI id: ask the bank for a
  merchant / current-account handle in the firm's name.
- `SITEBAHI_RZP_KEY_ID` — optional, and only the **public** key id, never a
  secret. Needed for cards, net banking and wallets. Leave it empty and the app
  offers UPI only, which needs no gateway and costs no fee.

Payers can hand off to an installed UPI app (GPay, PhonePe, Paytm or any other),
scan a QR the app generates, or copy the UPI id. On Windows there is no UPI app
to hand off to, so checkout shows the QR and the copyable id.

---

## Sign-in setup

Sign-in with a mobile number or a Google account is required — there is no guest
mode, because a ledger without an owner is not a ledger.

Out of the box the app runs in **demo OTP mode**: the code is derived from the
phone number itself and shown on the sign-in screen, so it needs no internet and
costs no SMS money and you can use the whole app immediately. For real SMS
delivery and real Google sign-in you must add your own Firebase project:

1. Create a Firebase project, enable **Phone** and **Google** under
   Authentication ▸ Sign-in method.
2. Put `google-services.json` in `android/app/` and `GoogleService-Info.plist`
   in `ios/Runner/`.
3. Add your app's SHA-1 and SHA-256 fingerprints to the Firebase Android app.
4. Switch **Settings ▸ Sign-in ▸ OTP delivery** to *Real SMS*.

Until step 4, the app tells you plainly that it is in demo mode rather than
pretending an SMS was sent. If Firebase mode is selected but the credentials are
missing, the sign-in screen says so instead of letting anyone in.

---

## Where your data lives

Everything — sites, days, entries, photos, exports — is on the device, in one
folder. Nothing is uploaded anywhere.

| Platform | Folder |
|---|---|
| Windows | `%APPDATA%\com.sitebahi\sitebahi` |
| Android | app-private storage (`/data/data/com.sitebahi.sitebahi`) |
| iOS | the app's Application Support directory |
| macOS | `~/Library/Application Support/com.sitebahi.sitebahi` |
| Linux | `~/.local/share/com.sitebahi.sitebahi` |

The Windows uninstaller **does not** delete that folder. It tells you where it
is and asks whether to keep it, and needs a second confirmation before it
deletes anything.

**Back up.** Use **Settings ▸ Your data ▸ Back up now** to write a single `.db`
file you can keep on a pen drive or in Drive; **Restore from a backup** reads it
back on any device. On Android and iOS a one-tap uninstall takes the data with
it, so a backup is the only safety net.

---

## Project layout

```
lib/
  app/          app shell, routes, global state
  core/         config, database, models, formatting, theme
  data/         repositories — one per area, all SQL lives here
  calc/         calculator catalogue, expression parser, engines
  services/     export (PDF/XLSX), payments, attachments, backup, sync
  features/
    auth/       sign-in, OTP
    sites/      home grid, site detail, day list, day page, entry form
    modules/    labour, materials, machinery, BOQ, MB, billing, docs …
    calc/       calculator UI
    reports/    report builder and export screens
    profile/    profile, subscription, plans
    settings/   settings, backup, payment setup, recycle bin
installer/      Inno Setup script for the Windows installer
scripts/        build scripts for every platform
test/           unit tests
```

Money is stored everywhere as an **integer number of paise**, never a double.
Dates are epoch milliseconds, plus a `YYYY-MM-DD` day key for grouping. Deletes
are soft (`deleted_at`) so the recycle bin can undo them.

## Development

```bash
flutter pub get      # dependencies
flutter analyze      # must report no issues
flutter test         # must pass
flutter run          # on any connected device or desktop
```

Windows debug builds need Developer Mode enabled
(`start ms-settings:developers`) because Flutter creates symlinks.

## Known limits

Stated plainly, so nothing here is a surprise:

- **Real SMS OTP and Google sign-in need your own Firebase project.** Until then
  the app runs in demo OTP mode and says so.
- **Cards and net banking need your own Razorpay key.** UPI works without one,
  and is already configured.
- **UPI shows the bank's registered name** on the payer's confirmation screen —
  *Saami Masi* for the shipped id. No app-side setting can change it; a
  different name means a different UPI id from the bank.
- **iOS binaries require a Mac.** No script can work around Xcode.
- **The Windows installer is not code-signed**, so SmartScreen warns on first
  run. Code-signing certificates are paid; SITEBAHI is free.
- **Offline activation is offline.** The subscription check runs on the device,
  and a determined person with a decompiler can defeat it. Server-side
  verification is the only real fix and would require a server SITEBAHI does not
  have.

---

Free software. No ads, no subscriptions to anyone but you, no data leaving the
device.
