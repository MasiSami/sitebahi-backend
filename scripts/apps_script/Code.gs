/**
 * SITEBAHI — the owner's list, as a Google Sheet, and the piece that turns Pro
 * on by itself when somebody pays.
 *
 * WHAT THIS IS
 * A Google Apps Script web app with four jobs:
 *
 *   doPost                 a device says "somebody signed up / signed in / says
 *                          they paid". The row is appended to the sheet.
 *   doGet                  the owner's phone or PC asks for the list back, with
 *                          the owner key. The rows come out as JSON.
 *   doPost ?action=paylink a device asks for a payment page for one purchase.
 *                          This script prices it and asks Razorpay to make one.
 *   doGet  ?action=paystatus  a device asks whether that purchase was paid. This
 *                          script asks Razorpay and answers, signed.
 *
 * The first two are free and need nothing but a Gmail account. The last two need
 * a Razorpay account (or any gateway — see the note above _gwCreateLink), and
 * they are what remove the human from the middle of a sale. Without them the app
 * still sells: the buyer types a UTR and the owner sends back an activation code,
 * exactly as before. Nothing here is required for the app to work.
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
 * RAZORPAY_KEY_SECRET is the one that matters most, and the reason this script
 * exists rather than the app talking to Razorpay directly: it can issue refunds
 * and read every transaction on the account. It stays here, in properties only
 * the owner's Google account can see, and never inside an APK.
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
//   RAZORPAY_KEY_ID      from the Razorpay dashboard, Account & Settings > API
//   RAZORPAY_KEY_SECRET  keys. Leave both unset and everything except automatic
//                        activation works exactly as before.
//   MONTHLY_PAISE        optional. The price of one month, in paise. Defaults to
//                        399900 (₹3,999) — set it here if you change the price
//                        in the app so the two cannot drift apart.
var PROPS = PropertiesService.getScriptProperties();
var SHEET_NAME = 'events';
var SALES_SHEET = 'payments';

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
  if (action !== 'event') return _json({ ok: false, error: 'unknown-action' });

  var body = (e && e.postData && e.postData.contents) || '';
  if (!body) _reject('empty body');

  var sig = (e && e.parameter && e.parameter.sig) || '';
  if (!_signatureOk(body, sig)) _reject('bad signature');

  var event = JSON.parse(body);

  // One writer at a time. Two devices posting in the same second would
  // otherwise both read the same last row and one of them would be lost.
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var sheet = _sheet();

    // An event carries its own id and the app retries until it gets a 2xx, so
    // the same row can arrive twice — a phone that sent successfully and lost
    // the reply will send again. Dropping the duplicate here is what keeps the
    // owner's totals honest.
    if (event.id && _seen(sheet, event.id)) {
      return _json({ ok: true, duplicate: true });
    }
    sheet.appendRow(_row(event));
  } finally {
    lock.releaseLock();
  }
  return _json({ ok: true });
}

function _row(ev) {
  var at = Number(ev.at) || Date.now();
  var paise = Number(ev.paise);
  return COLUMNS.map(function (c) {
    switch (c) {
      case 'at': return at;
      case 'when': return new Date(at);
      case 'rupees': return isNaN(paise) ? '' : paise / 100;
      case 'raw': return JSON.stringify(ev);
      default: return ev[c] === undefined || ev[c] === null ? '' : ev[c];
    }
  });
}

/** Has this event id already been written? Only the id column is read. */
function _seen(sheet, id) {
  var last = sheet.getLastRow();
  if (last < 2) return false;
  var col = COLUMNS.indexOf('id') + 1;
  var ids = sheet.getRange(2, col, last - 1, 1).getValues();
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
    if (action !== 'events') return _json({ ok: false, error: 'unknown-action' });

    var key = (e && e.parameter && e.parameter.key) || '';
    var expected = PROPS.getProperty('OWNER_KEY') || '';
    if (!expected) {
      return _json({ ok: false, error: 'OWNER_KEY is not set on this script.' });
    }
    if (!_equal(key, expected)) {
      // Named "refused" because Master admin turns exactly that into "That owner
      // key was refused" — a different problem from "nobody has signed up yet",
      // and it must not look the same on screen.
      return _json({ ok: false, error: 'refused' });
    }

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

    // Re-use before create. Razorpay refuses a second link carrying a
    // reference_id it already has, and the app's "Open again" button — and any
    // payer who taps pay twice — must not hit that refusal.
    var found = _gwFindLink(keys, ref);
    if (found && found.status !== 'cancelled' && found.status !== 'expired') {
      return _json({ ok: true, url: found.short_url, id: found.id, paise: priced.paise, reused: true });
    }

    var made = _gwCreateLink(keys, {
      ref: ref,
      paise: priced.paise,
      months: months,
      name: String(req.name || ''),
      email: String(req.email || ''),
      account: String(req.account || ''),
      coupon: priced.percent ? String(req.coupon || '') : '',
    });
    if (made.error) {
      if (made.duplicate) {
        // Two taps landing in the same instant: both looked, both found nothing,
        // one created it. Look once more before giving up — the page the other
        // request just made is the right answer to this one.
        var again = _gwFindLink(keys, ref);
        if (again && again.status !== 'cancelled' && again.status !== 'expired') {
          return _json({ ok: true, url: again.short_url, id: again.id, paise: priced.paise, reused: true });
        }
      }
      return _json({ ok: false, error: made.error });
    }

    _logSale(ref, made.id, priced, req);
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

    var link = _gwFindLink(keys, ref);
    if (!link) return _json({ ok: true, state: 'pending', paise: 0 });

    // Razorpay's own words: created | partially_paid | expired | cancelled |
    // paid. Only the last one is money in the account, and `partially_paid` is
    // explicitly not it — a part payment must not open the paid tier.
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
      _markPaid(ref, payId, paise);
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
  var monthly = Number(PROPS.getProperty('MONTHLY_PAISE')) || DEFAULT_MONTHLY_PAISE;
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

  var secret = PROPS.getProperty('SHARED_SECRET') || '';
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
// Razorpay's Payment Links API, and nothing else — no webhook, no callback page,
// no server to run. This script asks two questions ("make me a page", "was it
// paid?") over plain HTTPS with the owner's own keys, which is why the whole
// backend can be a spreadsheet.
//
// TO USE A DIFFERENT GATEWAY, replace only the three functions below. Every one
// of them returns this script's own shapes, not Razorpay's, so nothing above here
// knows which company took the money: _gwKeys() -> {id, secret} or null,
// _gwCreateLink() -> {short_url, id} or {error}, _gwFindLink() -> an object with
// .status, .short_url, .id, .amount_paid and .payments, or null.
// ---------------------------------------------------------------------------

function _gwKeys() {
  var id = PROPS.getProperty('RAZORPAY_KEY_ID') || '';
  var secret = PROPS.getProperty('RAZORPAY_KEY_SECRET') || '';
  // Both or neither. A key id with no secret cannot authenticate anything, and
  // answering 'no-gateway' sends the payer to the UPI path that does work.
  if (!id || !secret) return null;
  return { id: id, secret: secret };
}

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
function _gwCreateLink(keys, opts) {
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
function _gwFindLink(keys, ref) {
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
    var full = _gwOneLink(keys, best.id);
    if (full) return full;
  }
  return best;
}

/** One link by its own id, which is the response that carries `payments`. */
function _gwOneLink(keys, id) {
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
  var secret = PROPS.getProperty('SHARED_SECRET') || '';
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
  var secret = PROPS.getProperty('SHARED_SECRET') || '';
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
  'linkId',     // plink_...
  'paymentId',  // pay_... — this is what a refund needs
];

function _salesSheet() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = ss.getSheetByName(SALES_SHEET);
  if (!sheet) sheet = ss.insertSheet(SALES_SHEET);
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(SALE_COLUMNS);
    sheet.setFrozenRows(1);
  }
  return sheet;
}

/**
 * Writes the "a page was made for this" row.
 *
 * Swallows its own failures, and that is the important part: the payment page has
 * already been created when this runs, and throwing here would answer the payer
 * "the page could not be made" about a page that exists and that they may then pay
 * on twice. A missing row is a bookkeeping problem; a lost link is a lost sale.
 */
function _logSale(ref, linkId, priced, req) {
  try {
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      var sheet = _salesSheet();
      if (_saleRow(sheet, ref)) return; // a re-used link is not a second sale
      sheet.appendRow(SALE_COLUMNS.map(function (c) {
        switch (c) {
          case 'ref': return ref;
          case 'created': return new Date();
          case 'status': return 'created';
          case 'paise': return priced.paise;
          case 'rupees': return priced.paise / 100;
          case 'months': return Number(req.months) || '';
          case 'name': return String(req.name || '');
          case 'email': return String(req.email || '');
          case 'account': return String(req.account || '');
          case 'coupon': return priced.percent ? String(req.coupon || '') : '';
          case 'percent': return priced.percent || '';
          case 'linkId': return linkId || '';
          default: return '';
        }
      }));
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
 */
function _markPaid(ref, paymentId, paise) {
  try {
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      var sheet = _salesSheet();
      var row = _saleRow(sheet, ref);
      if (!row) return;
      var status = SALE_COLUMNS.indexOf('status') + 1;
      if (String(sheet.getRange(row, status).getValue()) === 'paid') return;
      sheet.getRange(row, status).setValue('paid');
      sheet.getRange(row, SALE_COLUMNS.indexOf('paid') + 1).setValue(new Date());
      if (paymentId) sheet.getRange(row, SALE_COLUMNS.indexOf('paymentId') + 1).setValue(paymentId);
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
function _signatureOk(body, sig) {
  var secret = PROPS.getProperty('SHARED_SECRET') || '';
  if (!secret) return true; // not configured yet — see the note at the top
  if (!sig) return false;
  var bytes = Utilities.computeHmacSha256Signature('event-v1|' + body, secret);
  var hex = bytes.map(function (b) {
    return ('0' + (b & 0xff).toString(16)).slice(-2);
  }).join('');
  return _equal(hex, String(sig).toLowerCase());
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
