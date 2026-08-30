What I need from you to switch on real OTP and Google sign-in
=============================================================

You asked for the list of things a Firebase project needs. Here it is, with the
reason for each one, because two of them cost money and one of them changes what
both stores make you declare.

Nothing in this file is needed for the APK and the setup.exe you are sending
people right now. Those work today, offline, with no account of yours attached
to anything. This is the list for the day you want a real SMS code instead of
"type your number and you are in".


READ THIS BEFORE YOU START — the honest trade-off
--------------------------------------------------
Right now SITEBAHI has no server. Nothing you type leaves the machine. That is
why the Play *Data safety* form and Apple *App Privacy* both say **no data
collected**, why review is straightforward, and why the app opens on a site with
no signal at all.

Firebase changes three things, and you should know them before spending:

1. **Money.** Phone sign-in has required a billing account (the *Blaze* plan)
   since September 2024. You are charged per successful OTP, at a rate that
   depends on the country; India is a paid band, not a free one. Read the live
   number on <https://firebase.google.com/pricing> under *Phone Authentication*
   before you decide — it has been revised more than once and I will not quote
   you a stale figure. Ten fictional test numbers stay free forever, so
   development costs nothing.
2. **Privacy paperwork.** A verified number means the number goes to Google.
   `store/play/data-safety.md` and the Apple *Data Not Collected* answer both
   become false and have to be rewritten before that version is uploaded. I do
   that rewrite; you just need to know it is not optional.
3. **Signal.** First sign-in would need internet. Today it does not.

My recommendation: send out the current build as it is, and do the Firebase work
the day you actually want verified numbers or a Google button — the app is
built so that switching it on is a change in one layer, not a rewrite.


PART A — the eight things to create
-----------------------------------
All of it is a browser and about twenty minutes. Step 7 needs the Apple
membership; skip it if you are only doing Android for now.

**1. The project.** <https://console.firebase.google.com> ▸ *Add project* ▸ name
it `SITEBAHI`. On the second screen it offers **Google Analytics — turn it
off.** Analytics is an advertising-identifier SDK; leaving it on would make the
"no data collected" declaration wrong all by itself and add a third privacy form
for nothing we use.

**2. Billing.** Project ▸ ⚙ ▸ *Usage and billing* ▸ *Modify plan* ▸ **Blaze**,
attach a card, then immediately set a **budget alert** (₹500/month is plenty for
a first year) so a runaway script cannot surprise you. Without Blaze the Phone
provider will not send a single real SMS.

**3. The Android app.** Project ▸ ⚙ ▸ *Your apps* ▸ *Add app* ▸ Android.
Package name, exactly: `com.sitebahi.sitebahi`. Then add **both** fingerprints
of the release key — the SHA-1 is what Google Sign-In matches on, the SHA-256 is
what Play Integrity and App Check use:

    SHA-1    B8:74:F8:F6:3D:6A:46:1D:83:73:99:6D:02:04:41:73:36:71:32:7D
    SHA-256  61:B2:09:A8:CD:B1:46:BE:6F:3A:90:16:6A:0A:50:9F:F3:A6:3E:E2:E4:A6:A6:21:ED:EC:F3:BF:98:0F:1D:A4

Those are public — they are derivable from any APK you hand out, so they are
safe to paste into a console or a chat. The keystore they came from is not.
Finish the wizard and **download `google-services.json`**.

**4. The iOS app.** Same screen ▸ *Add app* ▸ iOS. Bundle ID, exactly:
`com.sitebahi.sitebahi`. **Download `GoogleService-Info.plist`.**

**5. Turn the Phone provider on.** *Authentication* ▸ *Sign-in method* ▸ *Phone*
▸ Enable. On the same panel, open *Phone numbers for testing* and add two, for
example `+91 9327198035` with code `123456`. Test numbers never send a real SMS
and never cost anything, which is how I will test the flow without spending your
money.

**6. Turn the Google provider on.** *Authentication* ▸ *Sign-in method* ▸
*Google* ▸ Enable, and pick a **support email** (any Gmail you own — it is shown
on the consent screen). Firebase creates the OAuth client itself; there is
nothing to copy by hand as long as step 3's SHA-1 is in place.

**7. iOS push key — only if you have the Apple membership.**
<https://developer.apple.com/account> ▸ *Keys* ▸ **+** ▸ tick *Apple Push
Notifications service (APNs)* ▸ Continue ▸ Register ▸ **Download**. Apple lets
you download that `.p8` **once, ever** — save it where you saved the keystore
photo. Then Firebase ▸ ⚙ ▸ *Cloud Messaging* ▸ *APNs Authentication Key* ▸
upload it, with the **Key ID** (10 characters, in the filename) and your **Team
ID** (10 characters, top-right of the Apple site). This is what lets iOS verify
the app silently. Without it iOS still works, but every user sees a reCAPTCHA
web page before the SMS, which looks broken even though it is not.

**8. App Check — the "nobody should be able to hack it" step.** *App Check* ▸
register the Android app with **Play Integrity** and the iOS app with **App
Attest** ▸ then *APIs* ▸ *Authentication* ▸ **Enforce**. Without it, anyone who
pulls your `google-services.json` out of the APK — which is trivial, it ships in
every APK by design — can script your OTP endpoint and spend your SMS budget for
you. With it, requests from anything that is not the real signed app are refused
before they cost a paisa. This is the one step people skip and regret.


PART B — what to hand me, literally
-----------------------------------
Make the folder `D:\SITEBAHI-drop\`, put these in it, and say "done":

    google-services.json          from step 3   (safe, ships inside the APK anyway)
    GoogleService-Info.plist      from step 4   (same)
    AuthKey_XXXXXXXXXX.p8         from step 7   (SECRET — file only, never in chat)
    a note with: Key ID, Team ID, and the two test numbers you added

Do not paste the contents of the `.p8` into this chat, and do not mail it. It is
a key to your Apple account's push service; a file on your own disk is fine, a
copy in a chat log is not. The first two files are not secret — every Android
APK in the world contains its own `google-services.json`.


PART C — what I cannot do for you, and why
------------------------------------------
I have no browser session for your Google account or your Apple account, and
there is no command-line path that creates a Firebase project, attaches billing
and enables the Phone provider without an interactive Google login. So those
eight steps have to be your hands. That is the whole of your side.

Everything after the drop folder is mine: adding the SDKs, the OTP screen and
resend timer, the Google button, keeping the session across restarts, the error
cases (wrong code, expired code, no signal, number already used, SMS quota hit),
the tests, rewriting both stores' privacy declarations, and rebuilding the APK
and the setup.exe so you get the same one-click install you have now.


PART D — what changes in the app the day this lands
---------------------------------------------------
* Sign-up becomes: number ▸ real six-digit SMS ▸ verified. The Google button
  appears on the same screen. Guest entry stays impossible, as you asked.
* Someone already signed in stays signed in with no signal. Only the very first
  sign-in on a device needs the internet.
* Play *Data safety* becomes: collects **phone number**, purpose *account
  management*, transmitted off device, **not** shared with anyone, encrypted in
  transit, and deletable in-app — which stays true, because Profile ▸ Account ▸
  *Delete my account* already deletes everything.
* Apple *App Privacy* becomes: **Contact Info ▸ Phone Number**, linked to
  identity, used for *App Functionality* only. Not for tracking.
* Nothing about the ledger, the money, the calculators or the offline database
  changes. The site data still never leaves the device.
