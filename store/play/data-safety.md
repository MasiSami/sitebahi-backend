SITEBAHI — Play Console "Data safety" answers
=============================================
App content ▸ Data safety. Every answer below is a fact about the `play`
flavour of this build, not an aspiration. Where an answer looks surprisingly
empty, the reason is given, because the form is audited and a wrong answer is
treated as a policy violation even when it *over*-declares.


READ THIS FIRST — the answer depends on one build flag
------------------------------------------------------
Since version 1.0 the app can post a short event — "somebody signed up",
"somebody signed in" — to an endpoint the publisher owns, so that the publisher
can see who is using it. That endpoint is compiled in, never a setting:

    --dart-define=SITEBAHI_EVENTS_URL=https://…

**Built WITHOUT that define** (the default), nothing whatsoever leaves the
device: the events sit in a local `outbox` table and the Master admin screen
reads that one device's own history. The form is then answered **NO**, exactly
as it was in the first release.

**Built WITH it**, the app transmits data off the device and the form must be
answered **YES**, with the fields in Section 2. There is no middle answer, and
"it only sends a little" is not one.

Fill the form for **the artefact you are actually uploading**. If you are unsure
which one you built, run `strings` over the bundle and look for
`script.google.com`, or open Master admin: a build with no endpoint says so on
the *Everyone* tab in as many words.

Everything below assumes the endpoint IS compiled in, since that is the point of
having it.


SECTION 1 — DATA COLLECTION AND SECURITY
----------------------------------------
Does your app collect or share any of the required user data types?
    COLLECT: YES.   SHARE: NO.

    Play defines "collect" as transmitting data off the device, and "share" as
    transferring it to a *third party*. The endpoint is the publisher's own
    Google Sheet, read by nobody else, so this is collection and not sharing.
    Data the app merely *stores on the phone* stays out of scope for this
    question — the form's own help text says so — which is why the long list in
    Section 3 is not declared.

    There is still no analytics SDK, no crash reporter, no advertising id and no
    payment SDK anywhere in `pubspec.yaml`. The one outbound socket in the whole
    app is `dart:io HttpClient` in `lib/services/events_api.dart`, and
    `test/cloud_ledger_test.dart` fails the build if anything beyond the fields
    below is ever added to what it sends.


SECTION 2 — THE DATA TYPES TO TICK
----------------------------------
Three, and no others.

  Personal info ▸ Name
      Collected. Not shared. **Required** (the sign-up screen asks for it).
      Purpose: *Account management* only.
      Why: a row saying "somebody paid" that cannot say who is not a record of
      anything, and support is answering a person, not an id.

  Personal info ▸ Email address
      Collected. Not shared. **Required.** Purpose: *Account management* only.
      It is the sign-in identity, and the only way to answer someone who writes
      in.

  Personal info ▸ Phone number
      Tick this **only if** you are updating an app that had the old
      number-based sign-in. Accounts made from 1.0 onwards have no phone number
      at all, but an upgraded install can still carry one from before, and it
      travels with that account's events. A fresh listing does not need this row.
      Collected, not shared, *Optional*, purpose *Account management*.

Deliberately NOT ticked, and each for a reason a reviewer can check:

  Financial info ....... A `play` build has no paid tier: `AppConfig.isStoreBuild`
                         returns Pro for everyone, the price is nowhere, and the
                         UPI checkout is unreachable (`lib/app/app.dart:171`). So
                         no payment claim, no UTR and no amount can be produced
                         by the build you are uploading. The fields exist for the
                         sideloaded edition, which is not on Play.
  Location, Contacts,
  Photos, Files ........ Never transmitted. Photos of work are copied into the
                         app's private files directory and stay there.
  App activity ......... No screen views, no searches, no analytics of any kind
                         are sent. The events are account lifecycle facts, which
                         Play counts under the Personal info rows above.
  Device or other ids .. None collected. No advertising id, no Firebase
                         installation id, no device fingerprint.
  App info and
  performance .......... No crash reporter, no diagnostics.

Encrypted in transit? ......................... YES. Only `https` is accepted;
                                                an `http://` endpoint is refused
                                                at runtime and the build behaves
                                                as though it had none.
Can users request that their data be deleted? .. YES — see Section 4.


SECTION 3 — WHAT THE APP HOLDS ON THE PHONE (for your records, not the form)
---------------------------------------------------------------------------
Kept locally, and none of it transmitted — this is the line the app is built
around and the one `test/cloud_ledger_test.dart` exists to hold:

  Name and email address ....... the sign-in identity, `users` table (the two
                                 fields that DO also go off device, above)
  Account password ............. stored only as PBKDF2-HMAC-SHA256, 120,000
                                 rounds over a 16-byte random salt
                                 (`users.pw_hash`, `users.pw_salt`). Neither the
                                 password nor its hash is ever transmitted.
  Company name, GSTIN, address . optional, printed on exported reports
  Site names and addresses ..... `sites` table
  Worker and party names, phone  `workers`, `work_rates`
  Wages, rates, advances ....... `day_entries`, `payments`
  Vendor bills and RA bills .... `bills`, `measurements`
  Photos of work and bills ..... copied into the app's own files directory
  A 6-digit app-lock PIN ....... PBKDF2-HMAC-SHA256, 60,000 rounds over a
                                 16-byte random salt, in the `settings` table.
                                 The PIN itself is never written anywhere.

Everything above is removed by Profile ▸ Account ▸ Delete my account, which
drops the rows and the attachment files together.


SECTION 4 — DATA DELETION
-------------------------
  Users can request account deletion from inside the app .... YES
      Profile ▸ Account ▸ Delete my account, behind two confirmations. This is
      what Play policy requires and what Apple 5.1.1(v) requires. It also
      discards every event still waiting in the outbox — a deletion that first
      uploads your history is not a deletion — and queues one `accountDeleted`
      record carrying only the identity, which is what tells the publisher which
      row of their sheet to remove.

  Account deletion URL (web) ... https://sitebahi.github.io/privacy.html#delete
      Play asks for a URL as well as the in-app path. The generated privacy page
      carries a `#delete` section with the in-app steps and the support address
      to write to for the publisher-side copy.


SECTION 5 — SECURITY PRACTICES
------------------------------
Is all user data encrypted in transit? .... YES — https only, enforced in code.
Do you follow the Families policy? ........ Not applicable — not a Families app.
Independent security review? ............... No. Do not tick this; the badge
                                             requires a real third-party audit
                                             report and Play verifies it.


IF YOU UPLOAD A BUILD WITH NO ENDPOINT
--------------------------------------
Then Section 1 is **NO**, Play skips Sections 2 and 5 entirely, and Section 4's
in-app answer stays YES because the sign-up screen exists either way. Nothing
else changes.

