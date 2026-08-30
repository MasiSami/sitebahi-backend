/**
 * SITEBAHI — the owner's list, as a Google Sheet.
 *
 * WHAT THIS IS
 * A Google Apps Script web app with exactly two jobs:
 *
 *   doPost  a device says "somebody signed up / signed in / says they paid".
 *           The row is appended to the sheet.
 *   doGet   the owner's phone or PC asks for the list back, with the owner key.
 *           The rows come out as JSON.
 *
 * It is free, needs no credit card, no Firebase project and no server. The data
 * lands in a spreadsheet the owner already knows how to read, sort and filter.
 * See docs/OWNER-BACKEND.md for the click-by-click deploy.
 *
 * WHAT IT DELIBERATELY DOES NOT DO
 * It never receives a site, a day entry, a labour row or a rupee out of anybody's
 * ledger — the app does not send those, and this script would have nowhere to put
 * them. What arrives is who the account is, what happened, when, and for a
 * payment, how much and the reference. Nothing else.
 *
 * THE TWO SECRETS, AND WHAT EACH ONE IS WORTH
 * SHARED_SECRET matches SITEBAHI_ACTIVATION_SECRET in the app. It is compiled
 * into every copy of the app, so anybody who takes an APK apart can extract it.
 * Checking it keeps crawlers and stray scanners out of the sheet. It is not proof
 * of who sent a row, and this file says so out loud rather than implying more.
 *
 * OWNER_KEY is the opposite: it is not in the app at all. It lives here, in the
 * script's own properties, and is typed once into Master admin on the owner's
 * device. It is the only thing that can read the list back. A build handed to a
 * hundred users can write and cannot read.
 */

// --- what the script needs to know ----------------------------------------
// Both are read from Script Properties, so the values are never in this file and
// never in a screenshot of it. Project Settings > Script Properties.
//   OWNER_KEY      any long string you invent. This is what you type into
//                  Master admin.
//   SHARED_SECRET  the same value you build the app with
//                  (--dart-define=SITEBAHI_ACTIVATION_SECRET=...). Leave it
//                  unset and signature checking is skipped, which is fine while
//                  you are testing and worth setting before you hand the app out.
var PROPS = PropertiesService.getScriptProperties();
var SHEET_NAME = 'events';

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
// plumbing
// ---------------------------------------------------------------------------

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
