SITEBAHI — how to publish
=========================

Everything either console asks you to type or upload is already in this folder.
Nothing here needs editing before a first release; the walkthroughs below say
which file answers which screen.

    play/listing.txt          app name, short and full description, category
    play/data-safety.md       every answer for the Data safety form
    play/app-content.md       ads, target audience, news, COVID, data, ratings
    play/icon-512.png         the 512x512 app icon Play asks for
    play/feature-graphic.png  the 1024x500 banner Play asks for
    play/screenshots/         8 phone screenshots, exactly 1080x2160
    appstore/listing.txt      name, subtitle, keywords, description, review notes
    appstore/marketing-1024.png   the 1024x1024 icon App Store Connect asks for
    appstore/screenshots/     8 iPhone screenshots, exactly 1290x2796

Regenerate the screenshots any time with `scripts\shots.bat` (about a minute on
a machine that has already built the Windows app once). They are numbered to
read as a tour and should be uploaded in filename order.


STEP 0 — put the privacy policy on the web (both stores block without it)
-------------------------------------------------------------------------
Play will not let a release out of review without a reachable privacy policy,
App Store Connect will not accept a submission without one, and the URL is
already compiled into the app, so it has to be exactly this one:

    https://sitebahi.github.io/privacy.html

Do this once:

1. `dart run scripts/gen_legal_html.dart` — writes `site\index.html`,
   `site\privacy.html` and `site\support.html` out of `lib/core/legal.dart`, so
   the web copy and the copy shown inside the app cannot drift apart.
2. On GitHub, create a **public** repository named exactly
   `sitebahi.github.io` (the name is what makes Pages serve it at that
   address — any other name gives you a `/repo-name/` path and the compiled
   URL breaks).
3. Put the three files at the root of that repository and push.
4. Settings ▸ Pages ▸ Source: *Deploy from a branch*, branch `main`, folder
   `/ (root)`. It is live in about a minute.
5. Open `https://sitebahi.github.io/privacy.html#delete` and check it jumps to
   the deletion section. Play's Data safety form asks for that exact link.


GOOGLE PLAY
===========

1 — build the bundle
--------------------
    scripts\build_android.bat play

Produces `build\android\SITEBAHI-1.0.0-play.aab`, signed with the release
keystore and built with `--dart-define=SITEBAHI_STORE=play`. That define is not
cosmetic: it turns off the paid tier and hides the UPI checkout, because both
stores require anything sold inside an app to be sold through their own billing.
A bundle built without it would be rejected for pointing at outside payment.

**The keystore is the one thing that cannot be replaced.** It lives in
`D:\SITEBAHI-release\KEEP-THIS-SAFE\` (`sitebahi-release.jks` and
`key.properties`). Copy that folder onto a pen drive and into your own cloud
drive before you upload anything. Lose it and you can never update this app
again under the same package name — Play has no recovery path, and neither do
I. It is excluded from git on purpose; never commit it and never mail it.

2 — create the app
------------------
Play Console ▸ Create app. Name `SITEBAHI`, English (India), App, Free.
Package name is `com.sitebahi.sitebahi` and is fixed by the bundle you just
built — it cannot be changed after the first upload.

3 — the listing
---------------
Store presence ▸ Main store listing. Paste from `play/listing.txt`: app name
(30), short description (80), full description (4000). Then upload
`play/icon-512.png`, `play/feature-graphic.png`, and every file in
`play/screenshots/` under *Phone*. Play accepts 2 to 8; there are 8.

4 — the two forms that decide the release
-----------------------------------------
App content ▸ **Data safety**: answer it from `play/data-safety.md`, and read the
first page of that file before you start — the answer to "does your app collect
or share any of the required data types" **depends on whether the build carries
`--dart-define=SITEBAHI_EVENTS_URL=…`**. With it, the answer is *collect: yes,
share: no*, and exactly three Personal info rows are ticked. Without it, nothing
is transmitted and the answer is *no*. Data kept on the phone is out of scope for
that question either way. Guessing in either direction is a wrong declaration.

App content ▸ everything else (ads, target audience, news, data access,
government apps, financial features, content rating questionnaire): answer from
`play/app-content.md`. The expected content rating is IARC 3+ / everyone.

5 — the 12-tester rule, if this is a personal developer account
---------------------------------------------------------------
A developer account registered as an **individual** after November 2023 cannot
publish to production straight away. Google requires a closed test with at
least **12 testers who stay opted in for 14 continuous days** before the
*Apply for production* button does anything. Plan for that fortnight:

  Testing ▸ Closed testing ▸ create a track ▸ upload the .aab ▸ add an email
  list of 12+ people ▸ send them the opt-in link ▸ they must install and keep
  it installed.

A company account (needs a D-U-N-S number) skips this. Nothing about the app
changes either way — it is an account rule, not a review finding.

6 — release
-----------
Testing ▸ Internal testing first: upload the .aab, add yourself, install from
the link and open every tab once. Then promote to Closed (step 5 if it
applies), then Production ▸ Create new release ▸ upload ▸ roll out.

Review takes a few hours to a few days for a first release. The first bundle
must be uploaded by hand — Play's API cannot create a release for an app that
has never had one.


APPLE APP STORE
===============

What Apple needs that Google does not: a paid **Apple Developer Program**
membership in your name (yearly), and a **Mac** to build the .ipa — Apple's
code signing and Xcode run nowhere else. If you have no Mac, `codemagic.yaml`
in the repo root already contains a workflow called `ios-appstore` that rents
one; it needs an App Store Connect API key uploaded to Codemagic. Everything
else on this page is done from a browser.

The bundle identifier is `com.sitebahi.sitebahi`, the same as Android, and the
app is iPhone-only (`TARGETED_DEVICE_FAMILY = 1`), which is why App Store
Connect will not ask you for iPad screenshots.

1 — the app record
------------------
developer.apple.com ▸ Certificates, Identifiers & Profiles ▸ Identifiers ▸ new
App ID for `com.sitebahi.sitebahi`. Then App Store Connect ▸ My Apps ▸ + ▸ New
App: iOS, name and subtitle from `appstore/listing.txt`, primary language
English (India), the bundle ID you just made, SKU `sitebahi-1`.

2 — the listing
---------------
Paste from `appstore/listing.txt`: name (30), subtitle (30), promotional text
(170), keywords (100), description (4000), what's new, the three URLs and the
copyright line. Category Business / Productivity. Upload
`appstore/marketing-1024.png` as the app icon and every file in
`appstore/screenshots/` under **6.9-inch iPhone** — Apple scales that one set
down for every smaller iPhone, so no other size is needed.

3 — the two forms
-----------------
App Privacy: **Name** and **Email Address** under Contact Info — App
Functionality, linked to identity, not used for tracking — and nothing else on
Apple's list. That is the answer for a build carrying
`--dart-define=SITEBAHI_EVENTS_URL=…`; without it the answer is the older **Data
Not Collected**. The full breakdown, and why each other category stays unticked,
is in `appstore/listing.txt` under APP PRIVACY. There is no analytics SDK, no
crash reporter and no advertising identifier in the binary either way.

Age Rating: answer None / No to every question; the result is 4+. The exact
answers are listed at the end of `appstore/listing.txt`.

4 — review notes (this is the part that gets apps rejected)
-----------------------------------------------------------
Paste the *App Review Information* block from `appstore/listing.txt` verbatim
into the notes field. It tells the reviewer that they create an account
themselves with any name, password and email address — no OTP, no test account,
because accounts exist only on the device that made them — that the ledger stays
on the device, that there is nothing to buy, and where the two things review
always checks live: account deletion at Profile ▸ Account ▸ Delete my account
(Guideline 5.1.1(v)) and the optional camera/photo permission. Leaving that
field empty is the single most common reason a first submission comes back.

5 — build and upload
--------------------
On a Mac, in the repo:

    ./scripts/build_ios.sh appstore

It builds, signs, and — if the three App Store Connect API key variables are
set — uploads to TestFlight itself. Otherwise it leaves the .ipa in
`build/ios/ipa/` and prints how to send it with Transporter. Then in App Store
Connect: pick the build, answer the export-compliance question (**no** — the app
uses no encryption beyond what iOS itself provides for the standard PBKDF2 app
lock, which is exempt), and Submit for review.


REGENERATING ANYTHING HERE
==========================
    scripts\shots.bat                     both screenshot sets, from the real app
    dart run scripts/gen_legal_html.dart  the privacy/support/landing pages
    python scripts/gen_art.py             icon, feature graphic, marketing icon

The listing text and the two form-answer files are written by hand and are the
source of truth; if the app changes, change them in the same commit. In
particular: if a future version ever adds sync, cloud backup, analytics or a
payment SDK, `play/data-safety.md` and the App Privacy answer both become wrong
and must be rewritten before that version is uploaded.
