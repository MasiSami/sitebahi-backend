# Your own list of users — free, in a Google Sheet

**What this gives you.** A spreadsheet that fills itself in. Every time somebody
signs up, signs in, starts the trial, says they have paid, or gets Pro turned on,
a row appears. You read it in the Sheets app on your phone, or on the **Master
admin** screen inside SITEBAHI itself.

**And, if you want it,** the same script can take the money too, and switch Pro on
by itself the moment a payment clears — no bank statement to check, no code to
send back. That part is optional and it is **Part 4**; it needs a **PhonePe
merchant account** (or a Razorpay one — the script takes either) and nothing else.
Parts 1 to 3 are free and need only a Gmail address.

**What it costs.** Nothing. No credit card, no Firebase project, no server, no
monthly bill. Google Apps Script and Google Sheets are both free on an ordinary
Gmail account, and this uses well under the free limits — the quota is 20,000
requests a day.

**How long it takes.** About ten minutes, once.

---

## What lands in the sheet, and what never does

| Goes in | Never goes in |
| --- | --- |
| The account's name, email and (for older accounts) phone | Any site |
| What happened: signed up, signed in, trial, says paid, paid, Pro on, deleted | Any day's entry |
| When it happened, by the clock on that person's device | Any labour, material, machinery or measurement row |
| For a payment: the amount and the UTR reference they typed | Any rupee figure out of anybody's ledger |
| The account id, so two events can be matched to one person | Photos, documents, contacts, location |

The app does not send the rest, so this script has nothing to put anywhere even
if you asked it to. That is the point: the ledger stays on the phone it was typed
on, and you still get the four numbers a publisher needs.

---

## Part 1 — make the sheet and the script (about 6 minutes)

1. Go to **[sheets.new](https://sheets.new)** while signed in to the Google
   account you want to own this. Name the spreadsheet something like
   `SITEBAHI users`. You do not need to add any columns — the script creates the
   header row itself the first time an event arrives.

2. In that spreadsheet: **Extensions ▸ Apps Script**. A code editor opens in a
   new tab, with a file called `Code.gs` containing a stub `myFunction`.

3. Delete everything in that editor, then paste in the whole of
   **`scripts/apps_script/Code.gs`** from this repository. Press **Ctrl+S**.

4. Click the **gear icon (Project Settings)** in the left sidebar, scroll to
   **Script Properties**, and click **Add script property** twice:

   | Property | Value |
   | --- | --- |
   | `OWNER_KEY` | A long string you invent. This is the password you will type into Master admin. Make it long and unguessable — e.g. `sb-owner-7Kq2mV9tZr4XnL8pWd3Y`. |
   | `SHARED_SECRET` | The same value you pass to `--dart-define=SITEBAHI_ACTIVATION_SECRET=` when you build the app. |

   Click **Save script properties**.

   If you leave `SHARED_SECRET` unset the script accepts events without checking
   the signature. That is fine while you are testing. Set it before you hand the
   app to anybody, or the endpoint will accept anything that finds the URL.

   Two further properties — your PhonePe **client id** and **client secret** —
   turn on **automatic Pro activation**, where a buyer pays and Pro switches
   itself on without you being involved at all. They are optional and they come
   later, in Part 4. Everything below works without them.

5. Click **Deploy ▸ New deployment**. Click the **gear** next to "Select type"
   and choose **Web app**. Then:

   | Field | Set it to |
   | --- | --- |
   | Description | `sitebahi events` |
   | Execute as | **Me** (your own account) |
   | Who has access | **Anyone** |

   **"Anyone" is not the same as "anyone can read your users."** It means the URL
   can be reached without a Google sign-in, which it has to be — your users' phones
   are not signed in to your Google account. Reading the list still needs
   `OWNER_KEY`. Set this to "Only myself" and every phone gets a Google sign-in
   page instead of your script, and nothing will ever arrive.

6. Click **Deploy**. Google will ask you to authorise the script — it is your own
   script writing to your own sheet. Click through **Authorize access**, pick your
   account, then **Advanced ▸ Go to (project name) (unsafe)** ▸ **Allow**. That
   "unsafe" wording appears for every unpublished personal script; it means Google
   has not reviewed it, not that anything is wrong.

7. Copy the **Web app URL**. It looks like:

   ```
   https://script.google.com/macros/s/AKfycbx...long.../exec
   ```

   That URL is what the app posts to. Keep it — you need it in Part 2. It is not
   a secret in the sense a password is, but do not publish it either.

---

## Part 2 — build the app so it points there (about 3 minutes)

The endpoint is compiled in, not a setting, so nobody holding a phone can point
their events somewhere else or turn them off.

**The easy way.** Open `secrets.properties` in the project root and add one line:

```
events_url=https://script.google.com/macros/s/PASTE_YOURS/exec
```

Then build as you always do — `scripts\build_android.bat` and
`scripts\build_windows.bat` read that file and pass both the endpoint and the
activation secret for you. Do it once and every future release carries it.

**By hand,** if you would rather:

```bash
flutter build apk --release --split-per-abi --dart-define=SITEBAHI_EVENTS_URL=https://script.google.com/macros/s/PASTE_YOURS/exec --dart-define=SITEBAHI_ACTIVATION_SECRET=your-real-secret
```

```bash
flutter build windows --release --dart-define=SITEBAHI_EVENTS_URL=https://script.google.com/macros/s/PASTE_YOURS/exec --dart-define=SITEBAHI_ACTIVATION_SECRET=your-real-secret
```

Two things to keep straight:

- The `SHARED_SECRET` script property must be **byte-for-byte** the same string as
  `activation_secret` in `secrets.properties`. A mismatch is not a silent failure:
  events pile up in the outbox, get retried eight times, and then show up as
  **"given up on"** at the bottom of Master admin.
- Only `https` is accepted. An `http://` URL is refused outright and the build
  behaves as though it had no endpoint at all. These events carry names, email
  addresses and payment amounts, and sending them in the clear over somebody
  else's wifi is not a thing to leave to a flag.

---

## Part 3 — read your list

**In the app.** Open **Settings**, scroll to the very bottom, and **long-press**
the grey line that reads `SITEBAHI 1.0.0 • Know Every Site. Control Every Rupee.`
Master admin opens. It is a long press rather than a menu row on purpose: a row
labelled "Master admin" on a customer's phone is an invitation to poke at it.

There are two tabs at the top:

- **This device** — the sign-ups, sign-ins and payments that happened on the phone
  or PC in your hand. This works with no internet and with no backend at all, and
  it is what answers a support call about that one device.
- **Everyone** — every device running a build pointed at your endpoint. Type your
  `OWNER_KEY` once and tap **Read the list**; it is remembered on that device
  afterwards.

The four figures at the top are:

| Figure | What it counts |
| --- | --- |
| **Accounts** | Distinct accounts seen, not events. Twenty sign-ins from one account is one customer. |
| **Active, 7 days** | Accounts with any event in the last week. |
| **Paid** | Accounts with a **confirmed** payment. |
| **Confirmed** | Money actually received. Only confirmed payments are added up — a claim is somebody *saying* they paid, and totalling those would be a revenue figure made of hope. |

Long-press any event card to copy the whole line — name, what happened, when, the
amount and the UTR — ready to paste into a WhatsApp reply.

**In the sheet.** Open the spreadsheet. The `rupees` column is a plain number, so
you can total it, chart it, or filter the sheet by `event` to see just the
payments. The `raw` column holds the exact payload the device sent, which is there
so nothing is ever lost to a column this script does not know about yet.

---

## When somebody says they have paid

This is the path for money that arrived **by UPI, straight into your bank
account** — from a UPI app, or by the buyer pasting your UPI id into one. It is
the path every build has always had,
and it needs you for one reason only: a transfer into a personal VPA is announced
to exactly one party, your own bank. No app can ask a bank whether ₹3,999 came in
from a particular person, so somebody has to look. If you would rather nobody had
to, that is Part 4.

1. A `Says paid` row appears — amber, because it is the one event that asks you to
   do something. It carries the amount and the UTR the buyer typed.
2. Check your bank or UPI app for that UTR. Only that.
3. If the money is there, run **`scripts\mint_code.bat`** on your PC. It asks for
   the four values the buyer's message already contains, and prints an 8-character
   activation code. Send it back on WhatsApp. (For a discount instead, it is
   `scripts\make_coupon.bat` — that one is tied to the buyer's email address, so
   forwarding it to a friend gets the friend a refusal.)
4. When they enter the code, a `Paid` row and a `Pro on` row appear, and the
   **Confirmed** total goes up.

Nothing about that flow needs this backend — it worked offline before and still
does. The backend is what lets you see the claim without the customer having to
tell you twice.

---

## Part 4 — Pro that switches itself on (optional)

Everything else in this document is automatic already. A signup, a login, a trial
start and an account deletion all reach the sheet by themselves, and always have.
**Payment was the one exception**, for the reason in the section above: your bank
is the only party that learns a UPI transfer happened.

A payment gateway is the piece that changes that, because it will answer the
question. With the two properties below set, a purchase runs like this and you do
nothing at all:

1. The buyer picks a plan and taps **Pay ₹… now**.
2. The app asks your script for a payment page for that exact purchase. Your
   script works the price out itself, asks PhonePe for a page, and hands back the
   address. (It computes the price rather than trusting the app: a tampered build
   asking for a ₹1 link for a year gets a refusal, not a cheap year.)
3. The buyer pays on PhonePe's own page — UPI, card, net banking or wallet. No
   card number touches your app.
4. The app asks your script "was that reference paid?" every four seconds, and
   again whenever the buyer comes back to it. Your script asks PhonePe, and
   **signs** its answer.
5. On a signed `paid`, Pro turns on, and a `Paid` row and a `Pro on` row appear in
   your sheet — same rows you would have seen after minting a code by hand.

**There is no webhook to set up, and that is deliberate.** A webhook would mean
publishing a URL that anything on the internet can POST "this was paid" to, and
your script would have to work out which POSTs to believe. Polling asks PhonePe
directly and believes nothing it was not told by PhonePe, so there is no inbound
path to forge. If a PhonePe screen offers you a webhook or callback URL, you can
leave it blank.

### Setting it up with PhonePe

1. Open **[business.phonepe.com](https://business.phonepe.com)** and register as a
   merchant. Activating a live account needs **PAN, GST (if you have one) and a
   bank account** — the same KYC any gateway requires, and it is the part that
   takes a day or two on their side. Nothing else here waits on it.
2. In the business dashboard, find your API credentials. PhonePe has changed this
   screen more than once, so look for whichever of these you have:

   - **Developer Settings ▸ API Keys** (the current "PG Checkout v2" dashboard) —
     shows a **Client ID**, a **Client Secret** and a **Client Version**.
   - **Developer Settings ▸ Production/UAT credentials** (the older dashboard) —
     shows a **Merchant ID**, a **Salt Key** and a **Salt Index**.

   You only need one of the two sets. The script works out which generation of the
   API you are on from which properties you filled in, so you do not have to know
   or care which dashboard you were given.

3. Back in your Apps Script project: **gear icon ▸ Script Properties ▸ Add script
   property**. Fill in **one** of these groups:

   **If your dashboard showed a Client ID:**

   | Property | Value |
   | --- | --- |
   | `PHONEPE_CLIENT_ID` | The Client ID. Usually starts `SU25…`, or `TEST-M…` for a sandbox one. |
   | `PHONEPE_CLIENT_SECRET` | The Client Secret shown next to it. |
   | `PHONEPE_CLIENT_VERSION` | The Client Version, usually `1`. Leave it out and the script uses `1`. |

   **If your dashboard showed a Salt Key:**

   | Property | Value |
   | --- | --- |
   | `PHONEPE_MERCHANT_ID` | The Merchant ID. |
   | `PHONEPE_SALT_KEY` | The Salt Key. |
   | `PHONEPE_SALT_INDEX` | The Salt Index, usually `1`. Leave it out and the script uses `1`. |

   Then **Save script properties**. That is the whole setup. Properties apply the
   moment you save them — no new deployment, and **no app rebuild**. Copies of the
   app already on people's phones start activating automatically.

4. Optional properties:

   | Property | What it does |
   | --- | --- |
   | `PHONEPE_ENV` | `test` points the script at PhonePe's sandbox instead of the live hosts. Default `live`. |
   | `MONTHLY_PAISE` | The price of one month in paise (default `399900`, i.e. ₹3,999). Set it only if you change the price in the app, so the two cannot drift apart and start refusing each other's figures. |
   | `PHONEPE_OAUTH_BASE`, `PHONEPE_PG_BASE`, `PHONEPE_HERMES_BASE` | Override a base URL if PhonePe moves a host. Without these, a moved host would mean editing the script; with them it is one paste. You will almost certainly never need them. |

### Checking the credentials without spending a rupee

Open this in a browser, with your own `OWNER_KEY`:

```
https://script.google.com/macros/s/YOUR_ID/exec?action=paycheck&key=YOUR_OWNER_KEY
```

It says which provider and which API generation it detected, whether the
credentials were **accepted by PhonePe**, and what redirect address it will send
buyers back to. It creates nothing and charges nothing. It never prints a secret,
not even its length.

If it says `auth: ok`, your credentials work. If it says `SHARED_SECRET missing`,
fix that first — that is the one misconfiguration that takes real money and does
not switch Pro on.

### Using Razorpay instead

The script still takes Razorpay, unchanged. Set `RAZORPAY_KEY_ID` and
`RAZORPAY_KEY_SECRET` from **Account & Settings ▸ API keys ▸ Generate key** and
leave the PhonePe properties empty. If both are filled in, PhonePe wins.

### `SHARED_SECRET` stops being optional here

For events, an unset `SHARED_SECRET` only means signatures are not checked. For
automatic activation it is load-bearing: the script signs its "yes, that was
paid" with it, and **the app refuses to switch Pro on from an unsigned answer**.
That is deliberate — an unsigned `paid` is a sentence anything on the network
could have written, and it is not worth a paid tier.

So if the secret is missing, a buyer who pays gets told the payment went through
but could not be proved, and is asked to send you the reference. Their money is
fine; the automation simply is not. Set the property and it works.

### What it costs, and what it does not

- A gateway keeps a cut of each payment — PhonePe's UPI rate is typically the
  lowest of the options and cards cost more; check your own dashboard for the
  figure on your account. UPI-direct keeps 100%, and stays on the checkout screen
  underneath — nothing is removed.
- The client secret (or salt key) can read every transaction on your account, and
  on most accounts issue refunds. That is exactly why it lives in your script's
  properties, which only your Google account can see, and **never inside the app**.
  Anyone can take an APK apart.
- Your script never sees a card number. PhonePe's page takes those.
- It also fixes the payee-name complaint UPI could never answer. A `upi://` link
  carries a payee name and every UPI app throws it away and shows the name your
  **bank** has on the account instead. A gateway page shows the business name
  registered with the gateway. **Whatever you register as your PhonePe display
  name is what buyers will see** — that is the field to get right.

### Checking that it works end to end

`?action=paycheck` proves the credentials. It does not prove a payment, because
nothing but a payment does. Two ways:

- **Sandbox.** Set `PHONEPE_ENV=test` with sandbox credentials, buy a plan, and pay
  on the page PhonePe shows. Nothing real moves.
- **One rupee, live.** Set `MONTHLY_PAISE=100` for a minute, buy one month, pay it
  yourself, watch Pro come on, then set the price back. This is the only test that
  exercises the live credentials, the live hosts and your own bank account at once,
  and it costs a rupee.

Either way, watch the app: "Waiting for the payment…" should turn into "Payment
received — Pro is on." within a few seconds.
Your sheet grows a **`payments`** tab, one row per purchase, with the reference,
the amount, the plan, the buyer, and the `pay_…` id a refund would need.

There is also `node scripts/apps_script/selftest.js`, which runs the script's
coupon and signature code against the app's and prints a pass/fail list. It needs
nothing installed but Node, and it is worth running after any edit to `Code.gs` —
it catches the two mistakes that would only otherwise be found by a paying
customer.

---

## Nothing is lost by shipping before you set this up

Events have been queued in each device's outbox since version 1, whether or not a
build had anywhere to send them. The first build that carries an endpoint drains
the backlog **with its original dates**, so a user who signed up in August shows
up in the sheet as August and sorts where they belong.

So: hand out the current APK today if you want to, set this up next week, and ship
an update. You lose nothing but the waiting.

---

## If it does not work

| What you see | What it means |
| --- | --- |
| **"That owner key was refused."** | The key you typed does not match the `OWNER_KEY` script property. Check for a trailing space. |
| **"The endpoint did not answer with a list of events… deployed with access set to 'Anyone'."** | The deployment is set to "Only myself", so Google served a sign-in page. Deploy ▸ Manage deployments ▸ edit ▸ Who has access: Anyone. |
| **"OWNER_KEY is not set on this script."** | Part 1 step 4 was skipped, or saved on a different script. |
| **"The endpoint did not answer in time."** | Ordinary slow network. It retries by itself. |
| **"No network."** | Exactly that. Rows stay in the outbox. |
| Master admin says **"This build has no endpoint"** | The build was made without `SITEBAHI_EVENTS_URL`, or with an `http://` one. Rebuild with the define. |
| Events show as **"given up on"** | Eight failed attempts. Almost always `SHARED_SECRET` not matching `SITEBAHI_ACTIVATION_SECRET`. Fix the property — it applies immediately, no redeploy needed — then reinstall or wait for the next event to trigger a drain. |
| Sheet stays empty and nothing errors | You are looking at a different spreadsheet from the one the script is bound to. The script must be created from **Extensions ▸ Apps Script inside that sheet**, not as a standalone project. |
| A cell has an **apostrophe** in front of it in the formula bar | Deliberate, and worth knowing why. Anything a person types into the app arrives here as text for a cell, and a sheet treats a value starting with `=`, `+`, `-` or `@` as a formula. Somebody could therefore sign up under the name `=IMPORTDATA("https://…")` and have *your* spreadsheet fetch a stranger's URL — handing over the row it sits in — the moment you open it. The script puts an apostrophe in front of any value like that, which is how Sheets is told "this is text". It does not show in the cell, it survives a download to Excel, and the formula bar shows you exactly what the person actually typed. If you see one, that row is worth a look. |
| A long value ends in **…** | Capped at 300 characters (6,000 for `raw`). A device cannot decide how big a cell in your sheet is. |
| Only the newest rows are checked for duplicates | The script looks back 3,000 rows when deciding whether an event has already been written. A duplicate only ever comes from a phone that delivered a row and lost the reply, so it is minutes old, never 3,000 events old — and checking every id ever written would make each new sign-up slower than the last. |

And for automatic activation (Part 4):

| What the buyer sees | What it means |
| --- | --- |
| **"The owner has not connected a payment gateway yet."** | No complete credential pair is set — `PHONEPE_CLIENT_ID` **and** `PHONEPE_CLIENT_SECRET`, or `PHONEPE_MERCHANT_ID` **and** `PHONEPE_SALT_KEY`, or both Razorpay keys. Half a pair counts as none. The UPI path below it still works. Run `?action=paycheck` to see which. |
| **"KEY_NOT_CONFIGURED"** or **"AUTHORIZATION_FAILED"** in the error | PhonePe refused the credentials themselves — usually live keys against the sandbox host or the reverse. Check `PHONEPE_ENV`, then run `?action=paycheck`. |
| Buyer taps **"Open again"** and gets a fresh page each time | Correct, and unavoidable: PhonePe will not re-issue a checkout URL for an order it has already created. Each tap is a new attempt under the same purchase, and the `attempt` column in the `payments` tab counts them. If somebody pays twice, a `dupPaid` cell appears on that row with the second transaction id — refund it from your PhonePe dashboard. |
| **"…could not prove it — SHARED_SECRET is not set."** | Exactly that. The payment is real; set the property and the next one activates by itself. Activate this one with `scripts\mint_code.bat` from the reference they send you. |
| **"…did not verify against this build."** | `SHARED_SECRET` and the build's `SITEBAHI_ACTIVATION_SECRET` are different strings. Same fix as the "given up on" row above. |
| **"The owner's endpoint is an older version."** | The deployed script predates Part 4. Paste the current `Code.gs` in and **Deploy ▸ Manage deployments ▸ New version**. |
| **"The price this app shows and the price the owner's script computed do not agree."** | `MONTHLY_PAISE` on the script and `proMonthlyPaise` in the build disagree. Nothing was charged. |
| **"The owner's script would not accept that coupon."** | The coupon was minted with a different secret from the one the script holds. Nothing was charged. |
| Pays, and nothing happens for a minute | Normal for a few seconds. The app asks every four seconds for ten minutes, and again every time it is reopened — a phone that died on the payment page picks the purchase back up on the next visit to checkout. |

## Changing the script later

Edit the code, save, then **Deploy ▸ Manage deployments ▸ pencil icon ▸ Version:
New version ▸ Deploy**. The URL stays the same, so no app rebuild is needed.

Script *properties* take effect the moment you save them — no deployment step.

## If you outgrow the sheet

Nothing in the app is tied to Apps Script. It speaks four plain HTTPS requests —
a POST of one JSON event, a `GET ?key=…&limit=…` that answers `{"events":[…]}`,
and (only if you did Part 4) a `POST ?action=paylink` that answers
`{"ok":true,"url":…}` and a `GET ?action=paystatus&ref=…` that answers a signed
`{"ok":true,"state":"paid",…}`. The app has never spoken to a payment provider and
does not know which one you use — swapping PhonePe for Razorpay or anything else is
a properties change on the script, with no rebuild and nothing reinstalled.
Anything that answers those four requests can replace this: a
Cloud Function in front of Firestore, a rented VPS, a Cloudflare Worker. Point
`events_url` at it and rebuild; nothing else in the app changes. `docs/FIREBASE.md`
covers the Firebase route if you ever want it. Swapping the gateway for another
gateway is smaller still — three functions in `Code.gs`, marked as such.

The sheet is unlikely to be the thing that gives out first, though. Apps Script
allows 20,000 requests a day on a free account, and a Sheet holds ten million
cells — at fourteen columns that is several hundred thousand events.
