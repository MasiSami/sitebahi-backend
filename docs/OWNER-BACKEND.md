# Your own list of users — free, in a Google Sheet

**What this gives you.** A spreadsheet that fills itself in. Every time somebody
signs up, signs in, starts the trial, says they have paid, or gets Pro turned on,
a row appears. You read it in the Sheets app on your phone, or on the **Master
admin** screen inside SITEBAHI itself.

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

## Changing the script later

Edit the code, save, then **Deploy ▸ Manage deployments ▸ pencil icon ▸ Version:
New version ▸ Deploy**. The URL stays the same, so no app rebuild is needed.

Script *properties* take effect the moment you save them — no deployment step.

## If you outgrow the sheet

Nothing in the app is tied to Apps Script. `lib/services/events_api.dart` speaks
two plain HTTPS requests — a POST of one JSON event, and a
`GET ?key=…&limit=…` that answers `{"events":[…]}`. Anything that answers those
two can replace this: a Cloud Function in front of Firestore, a rented VPS, a
Cloudflare Worker. Point `events_url` at it and rebuild; nothing else in the app
changes. `docs/FIREBASE.md` covers the Firebase route if you ever want it.

The sheet is unlikely to be the thing that gives out first, though. Apps Script
allows 20,000 requests a day on a free account, and a Sheet holds ten million
cells — at fourteen columns that is several hundred thousand events.
