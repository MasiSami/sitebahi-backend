SITEBAHI — Play Console "App content" answers
=============================================
App content has nine declarations and Play will not let a release out of review
until every one is filled. These are the answers for this build, with the
reasoning, so the same answers can be given again next year without guessing.

Data safety has its own file: store/play/data-safety.md.


1. PRIVACY POLICY
-----------------
https://sitebahi.github.io/privacy.html

Mandatory for every app, collection or not. Generate the page with
`dart run scripts/gen_legal_html.dart` so it always matches the policy text
shown inside the app (Settings ▸ Privacy policy), then publish it on GitHub
Pages. A URL that 404s at review time is a rejection.


2. ADS
------
Does your app contain ads? .... NO

There is no ad SDK in pubspec.yaml, no ad network, and no promoted content of
any kind. Leave the "contains ads" badge off.


3. APP ACCESS
-------------
All or some functionality is restricted .... YES

Provide these instructions, because a reviewer meets the sign-in screen first:

    Tap "Sign up" and enter any name, any password of 8 characters or more, and
    any email address — for example review@example.com. The account is created
    on the device immediately and you are in; sign in afterwards with that same
    email and password. There is no OTP, no email confirmation and no server to
    wait for, which is why no test account is supplied: accounts exist only on
    the device that made them, so ours would not exist on yours. Nothing else in
    the app is gated.

    The optional 6-digit app lock is off until a user turns it on, so a fresh
    install never asks for a PIN.


4. CONTENT RATING  (IARC questionnaire)
---------------------------------------
Email address ..... support@sitebahi.app
Category .......... Utility, Productivity, Communication or Other

Answer every question NO:

  Violence, blood, sexual content, nudity ................... No
  Profanity or crude humour ................................. No
  References to or use of drugs, alcohol, tobacco ............ No
  Gambling, simulated gambling, real-money contests ......... No
  Horror or frightening content ............................. No
  Ability to interact, chat or exchange content with others .. No
      There is no messaging, no comments, no shared feed. Reports are exported
      as a file the user sends themselves with the OS share sheet.
  Shares the user's current location with other users ........ No
  Allows the purchase of digital goods ....................... No
      True for this build: the play flavour has no paid tier and no in-app
      product. If Play Billing is ever added, this answer changes.
  Contains user-generated content ............................ No
      Photos and notes are visible only to the person who entered them and are
      never uploaded anywhere.

Expected outcome: rated for everyone (IARC 3+ / ESRB Everyone / USK 0).


5. TARGET AUDIENCE AND CONTENT
------------------------------
Target age groups ..... 18 and over only
    A book-keeping tool for people running paid work. Selecting any group under
    13 pulls the app into the Families programme and its extra requirements for
    no benefit.
Appeal to children .... No
Ads shown to children . Not applicable (no ads)


6. NEWS APP
-----------
Is your app a news app? .... NO


7. COVID-19 CONTACT TRACING / STATUS
------------------------------------
Is your app a publicly available COVID-19 contact tracing or status app? .. NO


8. DATA SAFETY
--------------
See store/play/data-safety.md. Summary: collects nothing, shares nothing,
in-app account deletion available.


9. GOVERNMENT APPS
------------------
Is your app developed by or on behalf of a government? .... NO


10. FINANCIAL FEATURES
----------------------
Select: "My app doesn't provide any financial features."

The app records money that has already moved — wages paid, bills raised,
advances given — the way a paper register does. It is not a wallet, it does not
hold or move funds, it does not lend, and in this build it never launches a
payment. `lib/services/payments.dart` exists for the sideloaded (non-store)
edition and is unreachable here: `AppConfig.isStoreBuild` routes /plans and
/plans/checkout to an "everything included" page (lib/app/app.dart:170-172) and
hides the upgrade row (settings_page.dart:67), so no UPI intent and no payment
screen can be reached from a Play build.

Do NOT tick banking, lending, digital payments, crypto or insurance. Each one
opens a document-upload requirement (RBI licence, partner attestations) that
does not apply and would stall the release indefinitely.


11. HEALTH APPS
---------------
Does your app access health data or Health Connect? .... NO
