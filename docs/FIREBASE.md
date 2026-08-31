Firebase, if you ever want it — and why you no longer need it
=============================================================

**Read this first: you do not need a Firebase project, and you do not need a
credit card.** This file used to be a list of eight things to create in the
Firebase console, two of which cost money. That list is gone, and the reason it
is gone is worth a paragraph, because it is the single largest cost that has
been removed from this app.

The bill was never Firebase. It was **phone OTP**. Firebase has required a
billing account — the *Blaze* plan, with a card attached — for phone sign-in
since September 2024, and India is a paid SMS band, so every sign-up would have
cost you real paise. You cancelled OTP in favour of an email address and a
password, and with the SMS gone the whole reason for attaching a card went with
it.

What replaced it costs nothing at all:

| What you wanted | What ships today | What it costs |
| --- | --- | --- |
| Sign-up and sign-in | Name + password + email, hashed on the device with PBKDF2 | Nothing. No server. |
| "Forgot password" | An 8-character code you mint yourself with `scripts\make_reset.bat` | Nothing |
| "Show me who signed up and who paid" | A Google Sheet that fills itself in — **docs\OWNER-BACKEND.md** | Nothing. No card. |
| Pro activation after a UPI transfer | An 8-character code from `scripts\mint_code.bat` | Nothing |

So the answer to *"iske liye backend ho ya master admin ho ya database ho, jo
bhi banana hai"* turned out to be: a spreadsheet and about ten minutes, with no
project, no card and no monthly bill. Set it up from
[docs/OWNER-BACKEND.md](OWNER-BACKEND.md) and stop reading here.

The rest of this file exists for one reason only: so that the day the sheet is
genuinely too small, you know exactly what the alternative involves and what it
would change. Nothing below is needed for the APK or the setup.exe you are
handing out.


When the sheet is actually too small
------------------------------------
Not soon. Apps Script allows 20,000 requests a day on a free Gmail account, and
a Sheet holds ten million cells — at fourteen columns that is several hundred
thousand events. At one event per sign-in, that is years of a business much
larger than this one.

The two things that would really push you off it:

* **You want the list on a website, or more than one person reading it.** A
  spreadsheet is a spreadsheet; it has no login of its own beyond Google's.
* **You want the app to read something back from the server** — a licence check,
  a shared price list, a remote kill switch. The sheet is write-mostly by
  design, and that design is what makes it free.

What replacing it involves
--------------------------
Very little, and this is deliberate. `lib/services/events_api.dart` speaks two
plain HTTPS requests and nothing else:

    POST <url>?sig=<hmac>      body: one JSON event
    GET  <url>?key=…&limit=…   answers: {"events":[ … ]}

Anything that answers those two can take over: a Cloud Function in front of
Firestore, a €4 VPS, a Cloudflare Worker with a D1 table, a PHP file on the
Hostinger account you already pay for. Put its URL in `events_url=` in
`secrets.properties`, rebuild, and no other file in the app changes.

If that replacement is Firebase specifically
--------------------------------------------
Three steps, and — because there is no phone SMS anywhere in this app now — the
**free Spark plan is enough**, so no card is attached at any point:

1. <https://console.firebase.google.com> ▸ *Add project* ▸ `SITEBAHI`. On the
   second screen it offers **Google Analytics — turn it off.** Analytics is an
   advertising-identifier SDK; leaving it on would make the "no data collected"
   declaration wrong by itself and add a privacy form for something we do not
   use.
2. *Build ▸ Functions* — one HTTPS function that writes the posted event into
   Firestore and, on a GET with the right key, reads the last N back. It is the
   same twenty lines as `scripts/apps_script/Code.gs`, in JavaScript that runs
   somewhere else. (Cloud Functions on Spark are limited but free; if the free
   invocation allowance is the sticking point, that is the moment to compare a
   VPS, not to attach a card reflexively.)
3. Firestore rules that allow **nothing** from a client SDK. The app never
   speaks to Firestore directly — only to your function — so the rules can and
   should deny all reads and writes outright. That is what keeps a shipped APK
   from being able to read your customer list.

Two things that do **not** come back with Firebase, and should not:

* **The keystore fingerprints.** They were in this file for Google Sign-In,
  which is not part of the app. They are public and harmless
  (`B8:74:F8:…:32:7D` / `61:B2:09:…:1D:A4`, derivable from any APK you hand
  out), but nothing needs them today.
* **The APNs `.p8` key.** That was for silent iOS verification of SMS. With no
  SMS, there is nothing for it to verify, and Apple's once-only download is one
  fewer irreplaceable file for you to keep safe.

What would change in the privacy paperwork
------------------------------------------
Less than you would expect, because it has **already** changed. The moment the
app started sending you a row saying "this person signed up", it stopped being
"no data collected", and both store documents now say so:
`store/play/data-safety.md` ticks Name and Email Address under Personal info —
and nothing else — while `store/appstore/listing.txt` does the same under Contact
Info. Neither is shared with anyone, both are encrypted in transit, and both are
deletable in-app: *Delete my account* wipes the device and queues a tombstone
that tells you which row of the sheet to purge.

Moving that same handful of fields from a Google Sheet to Firestore does not
change a single answer on either store's form. Both are Google servers; both
receive exactly the fields listed in `docs/OWNER-BACKEND.md` and no others, and
`test/cloud_ledger_test.dart` fails the build if anything from anybody's ledger
— a site, a client, a labourer, a rupee — is ever added to that list.

Nothing about the ledger, the money, the calculators or the offline database
changes under any of this. The site data has never left the device and none of
these routes would move it.

