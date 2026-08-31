/**
 * Runs Code.gs under Node with the Apps Script services stubbed, and checks the
 * two things in it that no test in the app can reach: that its coupon decoder
 * agrees with CouponMint in lib/services/coupon_mint.dart, and that its signature
 * bytes are the ones PayGateway.paySignature produces.
 *
 * These are the two places where a silent disagreement costs real money — a
 * coupon the app honours and the script refuses stops the sale, and a signature
 * mismatch means the app refuses to switch Pro on for a payment that went
 * through. Both would only ever be discovered by a paying customer.
 *
 * Run:  node scripts/apps_script/selftest.js
 * Needs nothing installed. Not part of `flutter test` because it is JavaScript.
 */
'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const SECRET = 'test-secret-for-the-self-check-only';
const props = { SHARED_SECRET: SECRET, MONTHLY_PAISE: '' };

// --- the Apps Script services this file touches, in miniature ---------------
const sandbox = {
  PropertiesService: {
    getScriptProperties: () => ({ getProperty: (k) => (props[k] ? String(props[k]) : null) }),
  },
  Utilities: {
    // Apps Script hands back Java bytes, i.e. SIGNED. Returning unsigned numbers
    // here would let a missing `& 0xff` pass the self-check and fail in production.
    computeHmacSha256Signature: (message, secret) => {
      const mac = crypto.createHmac('sha256', Buffer.from(secret, 'utf8'));
      mac.update(Buffer.from(message, 'utf8'));
      return Array.from(mac.digest()).map((b) => (b > 127 ? b - 256 : b));
    },
    base64Encode: (s) => Buffer.from(s, 'utf8').toString('base64'),
  },
  SpreadsheetApp: {},
  LockService: {},
  UrlFetchApp: {},
  ContentService: { MimeType: { JSON: 'application/json' }, createTextOutput: (t) => ({ setMimeType: () => t }) },
  console,
};

const src = fs.readFileSync(path.join(__dirname, 'Code.gs'), 'utf8');
vm.createContext(sandbox);
vm.runInContext(src, sandbox, { filename: 'Code.gs' });

// --- an independent mint, mirroring CouponMint._encode ----------------------
// BigInt on purpose: the Dart side does this in 64-bit ints, and doing it here in
// doubles would reproduce whatever rounding bug it is meant to catch.
const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

function tag37(message) {
  const mac = crypto.createHmac('sha256', Buffer.from(SECRET, 'utf8'));
  mac.update(Buffer.from(message, 'utf8'));
  const b = mac.digest();
  let v = 0n;
  for (let i = 0; i < 8; i++) v = (v << 8n) | BigInt(b[i]);
  return v & ((1n << 37n) - 1n);
}

function mint(email, percent, days) {
  const who = email.trim().toLowerCase();
  const value = (BigInt(percent) << 53n) | (BigInt(days) << 37n) | tag37(`coupon-v1|${who}|${percent}|${days}`);
  let out = '';
  for (let i = 0; i < 12; i++) {
    out += ALPHABET[Number((value >> BigInt((11 - i) * 5)) & 31n)];
  }
  return out.replace(/(.{4})(?=.)/g, '$1-'); // the display form, groups of four
}

const dayNumber = (d) => Math.floor(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()) / 86400000);
const inDays = (n) => dayNumber(new Date(Date.now() + n * 86400000));

let failed = 0;
function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'}  ${name}${ok ? '' : `  (got ${JSON.stringify(got)}, want ${JSON.stringify(want)})`}`);
}

// --- coupons ----------------------------------------------------------------
const buyer = 'ramesh@example.com';
const live = inDays(30);

check('a minted 50% coupon verifies', sandbox._couponPercent(mint(buyer, 50, live), buyer), 50);
check('1% — the smallest', sandbox._couponPercent(mint(buyer, 1, live), buyer), 1);
check('100% — the largest', sandbox._couponPercent(mint(buyer, 100, live), buyer), 100);
check('every percentage round-trips', (() => {
  for (let p = 1; p <= 100; p++) {
    if (sandbox._couponPercent(mint(buyer, p, live), buyer) !== p) return p;
  }
  return 'all';
})(), 'all');

check('another account is refused', sandbox._couponPercent(mint(buyer, 50, live), 'someone.else@example.com'), 0);
check('case and spacing in the email do not matter',
  sandbox._couponPercent(mint(buyer, 50, live), '  Ramesh@Example.COM '), 50);
check('lower case typed by the buyer is accepted',
  sandbox._couponPercent(mint(buyer, 25, live).toLowerCase(), buyer), 25);
check('O for 0 and l for 1 are forgiven', (() => {
  const code = mint(buyer, 40, live);
  const typed = code.replace(/0/g, 'O').replace(/1/g, 'l');
  return sandbox._couponPercent(typed, buyer);
})(), 40);
check('the dashes are optional', sandbox._couponPercent(mint(buyer, 40, live).replace(/-/g, ''), buyer), 40);
check('spaces instead of dashes', sandbox._couponPercent(mint(buyer, 40, live).replace(/-/g, ' '), buyer), 40);

check('one changed character is refused', (() => {
  const raw = mint(buyer, 50, live).replace(/-/g, '');
  const at = ALPHABET.indexOf(raw[11]);
  const swapped = raw.slice(0, 11) + ALPHABET[(at + 1) % 32];
  return sandbox._couponPercent(swapped, buyer);
})(), 0);
check('an expired coupon is refused', sandbox._couponPercent(mint(buyer, 50, inDays(-3)), buyer), 0);
check('today is still valid', sandbox._couponPercent(mint(buyer, 50, inDays(0)), buyer), 50);
check('a made-up code is refused', sandbox._couponPercent('ABCD-EFGH-JKMN', buyer), 0);
check('a short code is refused', sandbox._couponPercent('ABCD-EFGH', buyer), 0);
check('an empty code is refused', sandbox._couponPercent('', buyer), 0);

// The 60-bit hazard, made explicit: a coupon whose tag has its high bits set is
// the one a `value = value * 32 + i` decoder gets wrong, because the result stops
// being an exact integer past 2^53.
check('a coupon with a full-width tag verifies', (() => {
  for (let p = 1; p <= 100; p++) {
    for (let d = live; d < live + 40; d++) {
      if (tag37(`coupon-v1|${buyer}|${p}|${d}`) > (1n << 36n)) {
        return sandbox._couponPercent(mint(buyer, p, d), buyer) === p ? 'verified' : `lost p=${p} d=${d}`;
      }
    }
  }
  return 'none found';
})(), 'verified');

// --- pricing ----------------------------------------------------------------
const gross = (m) => 399900 * m;
check('one month, no coupon', sandbox._priceFor(1, '', buyer).paise, gross(1));
check('twelve months, no coupon', sandbox._priceFor(12, '', buyer).paise, gross(12));
check('50% off twelve months', sandbox._priceFor(12, mint(buyer, 50, live), buyer).paise, gross(12) / 2);
check('100% off is zero', sandbox._priceFor(3, mint(buyer, 100, live), buyer).paise, 0);
check('a coupon for someone else stops the sale',
  sandbox._priceFor(3, mint('other@example.com', 50, live), buyer).problem, 'coupon-refused');
check('a coupon with no email stops the sale',
  sandbox._priceFor(3, mint(buyer, 50, live), '').problem, 'coupon-needs-email');
// The rounding that has to agree with AccountRepo._discountPaise: 33% of ₹3,999
// is 131,967 paise exactly, and 7% of one month is 27,993 — both round cleanly,
// so the test that matters is one that does not.
check('the discount rounds the same way as the app', (() => {
  const bad = [];
  for (let p = 1; p <= 100; p++) {
    for (const m of [1, 3, 6, 12]) {
      const g = gross(m);
      const dart = Math.round(g * p / 100); // (gross * percent / 100).round()
      const got = sandbox._priceFor(m, mint(buyer, p, live), buyer).paise;
      if (got !== g - dart) bad.push(`${p}%/${m}m`);
    }
  }
  return bad.length ? bad : 'all agree';
})(), 'all agree');

// --- signatures -------------------------------------------------------------
const hmacHex = (prefix, message) =>
  crypto.createHmac('sha256', Buffer.from(SECRET, 'utf8')).update(Buffer.from(prefix + message, 'utf8')).digest('hex');

check('_paySign matches PayGateway.paySignature',
  sandbox._paySign('paystatus|pay_123|paid|399900|pay_Nq8x'),
  hmacHex('pay-v1|', 'paystatus|pay_123|paid|399900|pay_Nq8x'));
check('a status signature is accepted',
  sandbox._paySignatureOk('pay_123', hmacHex('pay-v1|', 'pay_123')), true);
check('upper-case hex is accepted',
  sandbox._paySignatureOk('pay_123', hmacHex('pay-v1|', 'pay_123').toUpperCase()), true);
check('an event signature is not a pay signature',
  sandbox._paySignatureOk('pay_123', hmacHex('event-v1|', 'pay_123')), false);
check('no signature is refused', sandbox._paySignatureOk('pay_123', ''), false);
check('_signatureOk matches eventSignature',
  sandbox._signatureOk('{"id":"e1"}', hmacHex('event-v1|', '{"id":"e1"}')), true);
check('a pay signature is not an event signature',
  sandbox._signatureOk('{"id":"e1"}', hmacHex('pay-v1|', '{"id":"e1"}')), false);

// A rupee amount is signed as the digits the app sends, so anything that changed
// the number's spelling — a trailing .0 — would break every activation.
check('the amount is signed as plain digits',
  sandbox._paySign('paystatus|r|paid|' + 399900 + '|p'), hmacHex('pay-v1|', 'paystatus|r|paid|399900|p'));

console.log(failed ? `\n${failed} check(s) FAILED` : '\nall checks passed');
process.exit(failed ? 1 : 0);
