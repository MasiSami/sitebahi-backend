SITEBAHI — Play Console "Data safety" answers
=============================================
App content ▸ Data safety. Every answer below is a fact about the `play`
flavour of this build, not an aspiration. Where an answer looks surprisingly
empty, the reason is given, because the form is audited and a wrong answer is
treated as a policy violation even when it over-declares.

Why this form is almost entirely "No": SITEBAHI has no server. There is no
`http` package, no `dio`, no Firebase, no analytics SDK, no crash reporter and
no payment SDK anywhere in `pubspec.yaml` — the only outbound action in the app
is `url_launcher` handing a `upi:`/`mailto:`/`tel:`/`https:` URL to whatever app
the user already has, which Play counts as the *other* app's traffic, not ours.
The ledger lives in a SQLite file inside the app's private storage.

(The `android.permission.INTERNET` line in the manifest is Flutter's own
default and is what the debug VM service uses. Nothing in `lib/` opens a
socket. Play does not ask about permissions on this form, but a reviewer who
notices the permission will look for exactly this explanation.)


SECTION 1 — DATA COLLECTION AND SECURITY
----------------------------------------
Does your app collect or share any of the required user data types?
    NO

    Play defines "collect" as transmitting data off the device, and "share" as
    transferring it to a third party. SITEBAHI does neither. Data the app
    *stores on the phone* is explicitly out of scope for this question — the
    form's own help text says so — so declaring it here would be wrong, not
    merely cautious.

Because the answer is No, Play skips the whole data-type matrix, the
"encrypted in transit" question and the "deletion request" question. If a
future version adds sync, backup-to-cloud, analytics or a payment SDK, this
file must be rewritten before that version is uploaded.


SECTION 2 — WHAT THE APP HOLDS ON THE PHONE (for your records, not the form)
---------------------------------------------------------------------------
Kept locally, never transmitted:

  Name and mobile number ....... the sign-in identity, `users` table
  Company name, GSTIN, address . optional, printed on exported reports
  Site names and addresses ..... `sites` table
  Worker and party names, phone  `workers`, `work_rates`
  Wages, rates, advances ....... `day_entries`, `payments`
  Vendor bills and RA bills .... `bills`, `measurements`
  Photos of work and bills ..... copied into the app's own files directory
  A 6-digit app-lock PIN ....... stored only as PBKDF2-HMAC-SHA256 (60,000
                                 rounds) over a 16-byte random salt, in the
                                 `settings` table. The PIN itself is never
                                 written anywhere.

Everything above is removed by Profile ▸ Account ▸ Delete my account, which
drops the rows and the attachment files together.


SECTION 3 — DATA DELETION
-------------------------
The app has a sign-up screen, so answer the account-deletion questions as:

  Users can request account deletion from inside the app .... YES
      Profile ▸ Account ▸ Delete my account, behind two confirmations. This is
      what Play policy requires and what Apple 5.1.1(v) requires.

  Account deletion URL (web) ... https://sitebahi.github.io/privacy.html#delete
      Play asks for a URL as well as the in-app path. The generated privacy
      page carries a `#delete` section explaining the in-app steps, which is
      the correct answer for an app with no server: there is no account on any
      of our systems to delete remotely, only the copy on the phone.


SECTION 4 — SECURITY PRACTICES
------------------------------
Is all user data encrypted in transit? .... Not applicable — no data in transit.
Do you follow the Families policy? ........ Not applicable — not a Families app.
Independent security review? ............... No. Do not tick this; the badge
                                             requires a real third-party audit
                                             report and Play verifies it.
