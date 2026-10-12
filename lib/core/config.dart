/// SITEBAHI configuration — everything you might want to change lives here.
///
/// Anything to do with collecting subscription money is *publisher* config, not
/// user config: it is fixed at build time and there is deliberately no screen
/// that can change it. If a person who installed the app could edit the UPI id,
/// they could point it at their own account, pay themselves ₹1, submit that
/// reference and be granted Pro. A `--dart-define` supplies the value for CI
/// builds so no real handle has to sit in git history.
library;

class AppConfig {
  const AppConfig._();

  static const appName = 'SITEBAHI';
  static const appTagline = 'Know Every Site. Control Every Rupee.';
  static const appVersion = '1.0.0';

  // ---- which storefront this binary is for ---------------------------------
  //
  // `direct`   sideloaded APK, Windows installer, portable folder. Sold by the
  //            publisher, so it carries the paid tier and the UPI checkout.
  // `play`     Google Play. `appstore` Apple App Store.
  //
  // Both stores require that anything unlocked inside the app is bought through
  // their own billing (Play Billing / StoreKit), and neither permits an app to
  // take payment for it another way or point the user at one. SITEBAHI has no
  // store billing integration yet, so a store build carries no paid tier at
  // all: every feature is on, there is no price anywhere, and the checkout
  // screens are unreachable. That is compliant and honest, where shipping a UPI
  // paywall to either store would be rejected.
  //
  //   flutter build appbundle --release --dart-define=SITEBAHI_STORE=play
  //   flutter build ipa       --release --dart-define=SITEBAHI_STORE=appstore
  static const store =
      String.fromEnvironment('SITEBAHI_STORE', defaultValue: 'direct');

  /// True for a build headed to Google Play or the App Store.
  static bool get isStoreBuild => store == 'play' || store == 'appstore';

  // ---- links the stores require --------------------------------------------
  //
  // Both consoles insist on a reachable privacy-policy URL before a listing can
  // be submitted, and Apple wants a support URL too. The same text is also
  // rendered inside the app (Settings ▸ About ▸ Privacy) so it is readable with
  // no internet, which is the state this app is usually in.
  static const privacyPolicyUrl = String.fromEnvironment(
    'SITEBAHI_PRIVACY_URL',
    defaultValue: 'https://sitebahi.github.io/privacy.html',
  );
  static const supportEmail = String.fromEnvironment(
    'SITEBAHI_SUPPORT_EMAIL',
    defaultValue: 'support@sitebahi.app',
  );

  /// WhatsApp, because that is where these conversations actually happen. It is
  /// shown on the forgotten-password screen: with no mail server of its own, this
  /// build's reset code has to be asked for, and a screen that does not say where
  /// to ask is a screen that ends in a locked-out customer.
  static const supportPhone = String.fromEnvironment(
    'SITEBAHI_SUPPORT_PHONE',
    defaultValue: '+91 93271 98035',
  );

  // ---- the owner's list ----------------------------------------------------
  //
  // Where a device posts the handful of events the owner is allowed to see — a
  // sign-up, a sign-in, a payment claim, an activation. Nothing out of anybody's
  // ledger. See lib/services/cloud_ledger.dart for what is sent and
  // docs/OWNER-BACKEND.md for the endpoint that receives it.
  //
  //   flutter build apk --release \
  //     --dart-define=SITEBAHI_EVENTS_URL=https://script.google.com/macros/s/AKfy.../exec
  //
  // Empty by default, and an empty value is not a broken build: the events queue
  // on the device and Master admin shows that device's own history. Only an
  // https URL is accepted — these events name people and say what they paid.
  static const eventsUrl = String.fromEnvironment('SITEBAHI_EVENTS_URL', defaultValue: '');

  /// The new PostgreSQL-backed API for direct UPI payments.
  /// Events, payment confirmations, and admin actions go here.
  static const backendUrl = String.fromEnvironment('SITEBAHI_BACKEND_URL', defaultValue: '');

  static bool get hasBackend => backendUrl.isNotEmpty && Uri.tryParse(backendUrl)?.isScheme('https') == true;

  /// The one secret behind activation codes, coupons, reset codes, and the
  /// signature on an uploaded event. Held here so there is one definition of the
  /// default to compare against; the four users of it keep themselves apart with
  /// their own prefixes inside the signed message rather than with four secrets.
  static const activationSecret = String.fromEnvironment(
    'SITEBAHI_ACTIVATION_SECRET',
    defaultValue: 'sitebahi-offline-activation-v1',
  );

  /// True when a real secret was compiled in. Minting anything with the public
  /// default is refused, because a code any reader of the source can also mint is
  /// not a code.
  static bool get hasPrivateSecret => activationSecret != 'sitebahi-offline-activation-v1';

  // ---- pricing -------------------------------------------------------------
  //
  // THE ONE PRICE LIST. Every screen that shows a Pro price and the amount the
  // backend charges are derived from this table, so the app and the server can
  // never disagree about what a plan costs.
  //
  // Each entry is `(months, originalPaise, salePaise)`. The original is the
  // struck-through list price; the sale is what is actually charged. The
  // percentage shown is computed from those two numbers rather than stored, so
  // editing either price cannot leave a stale "20% OFF" behind.
  //
  // Sale prices are the authoritative payable amounts. The backend derives its
  // order amount from the same figures (see SITEBAHI-SERVER plan pricing).
  static const proPlans = <(int months, int originalPaise, int salePaise)>[
    (1, 499900, 399900),    // ₹4,999 → ₹3,999
    (3, 1499700, 1199700),  // ₹14,997 → ₹11,997
    (6, 2999400, 2399400),  // ₹29,994 → ₹23,994
    (12, 5998800, 4679100), // ₹59,988 → ₹46,791
  ];

  /// Sale price of one month, kept for the handful of places that quote a
  /// per-month figure rather than a plan total.
  static int get proMonthlyPaise => salePaiseFor(1);

  static const currency = 'INR';

  /// Free tier: how many live sites, and which calculators.
  static const freeSiteLimit = 2;
  static const freeCalculatorIds = {'basic', 'area_rectangle'};

  /// One-time Pro trial a user may self-start from the paywall.
  static const trialDays = 3;

  static List<int> get monthOptions => [for (final p in proPlans) p.$1];

  static (int, int, int) _planFor(int months) {
    for (final p in proPlans) {
      if (p.$1 == months) return p;
    }
    // An unknown duration falls back to the first plan rather than throwing on
    // a screen. Callers only ever pass a value from [monthOptions].
    return proPlans.first;
  }

  /// The struck-through original (list) price for a duration, in paise.
  static int originalPaiseFor(int months) => _planFor(months).$2;

  /// The authoritative payable amount for a duration, before any coupon.
  static int salePaiseFor(int months) => _planFor(months).$3;

  /// Whole-percent discount, computed from the two configured prices.
  static int discountPercentFor(int months) {
    final (_, original, sale) = _planFor(months);
    if (original <= 0) return 0;
    return ((original - sale) / original * 100).round();
  }

  /// Sale price for a duration. The name is kept because every existing caller
  /// (quotes, payment rows, the plans screen) already reads it this way.
  static int grossPaiseFor(int months) => salePaiseFor(months);

  // ---- payment destination (build-time only, never a user setting) ---------
  //
  // Subscription money lands in this UPI account. The payer's app shows the
  // name the *bank* has on the account — no app can change that — and for this
  // handle that name is "Saami Masi", which is what should appear.
  //
  // A build can point somewhere else without touching this file:
  //   flutter build apk --release --dart-define=SITEBAHI_UPI_VPA=other@bank
  // Nothing at runtime can override it. See the note on this class.
  static const defaultUpiVpa =
      String.fromEnvironment('SITEBAHI_UPI_VPA', defaultValue: 'samimasi5088@okaxis');
  static const defaultUpiPayeeName =
      String.fromEnvironment('SITEBAHI_UPI_NAME', defaultValue: 'Saami Masi');
  static const defaultRazorpayKeyId = String.fromEnvironment('SITEBAHI_RZP_KEY_ID');

  /// A hosted payment page — a Razorpay Payment Page, a Cashfree or PayU payment
  /// link, anything with a public URL that collects a card.
  ///
  /// This is how Card and Net banking become possible at all. UPI hand-off is a
  /// mobile-only trick (there is no UPI app on Windows to hand off to) and an
  /// in-app card form needs a gateway SDK plus a server to verify the signature.
  /// A hosted page needs neither: the app opens a browser, the gateway takes the
  /// card, and the payer comes back with a reference. It therefore works
  /// identically on Android, iOS and Windows.
  ///
  /// Leave it empty and checkout offers UPI only, which is honest — nothing
  /// pretends to accept a card when no gateway exists to take one.
  ///   flutter build apk --release --dart-define=SITEBAHI_PAY_URL=https://rzp.io/l/xxxx
  static const defaultPayPageUrl = String.fromEnvironment('SITEBAHI_PAY_URL');

  // ---- behaviour knobs ----------------------------------------------------
  /// A day's expense above (site average × this) raises an abnormal-expense alert.
  static const abnormalExpenseMultiplier = 2.5;

  /// Days past planned end date before a site is flagged delayed.
  static const delayGraceDays = 7;

  static const maxPhotoDimension = 1600;
  static const photoQuality = 82;
}

/// Settings keys used across features. Keeping them in one place stops two
/// screens inventing two spellings of the same key.
class SKey {
  const SKey._();

  static const themeMode = 'theme_mode'; // system | light | dark
  static const currency = 'currency';
  static const dateFormat = 'date_format';
  static const unitSystem = 'default_unit_system'; // metric | imperial
  static const abnormalMultiplier = 'abnormal_expense_multiplier';
  static const lowStockAlerts = 'low_stock_alerts';
  static const delayGraceDays = 'site_delay_grace_days';

  static const activeUserId = 'active_user_id';
  static const trialUsed = 'trial_used';
  static const authToken = 'auth_token';

  // There are deliberately no keys here for the UPI id, the payee name, the
  // Razorpay key or the payment mode. They used to exist, and a settings row is
  // editable by whoever holds the device: pointing the UPI id at your own handle,
  // paying yourself ₹1 and submitting that reference granted Pro, because an
  // offline check can only confirm that *a* reference was entered. The payment
  // destination is publisher config and lives in the binary — see AppConfig and
  // PaySetup.publisher(). Do not reintroduce it as a setting.

  // ---- app lock ------------------------------------------------------------
  //
  // There is no OTP key here and no sign-in provider key. An earlier build shipped
  // a `demo` OTP that derived the code from the phone number and printed it on
  // screen, with a `firebase` mode that was never implemented. Nothing verified
  // anything, so the six digits were theatre. It is gone: an account is created
  // against a mobile number, and the thing that actually keeps another pair of
  // hands out of the ledger is the app lock below.
  //
  // `appLockHash` is a PBKDF2-HMAC-SHA256 digest of the PIN; empty means the lock
  // is off. `appLockFails` and `appLockUntil` implement the lockout that makes a
  // 6-digit PIN worth having — without them it is 10^6 guesses at machine speed.
  static const appLockHash = 'app_lock_hash';
  static const appLockSalt = 'app_lock_salt';
  static const appLockFails = 'app_lock_fails';
  static const appLockUntil = 'app_lock_until';

  static const lastBackupAt = 'last_backup_at';

  /// The owner's read key for Master admin, on the owner's own device only.
  ///
  /// It is stored so it does not have to be typed every time the screen is
  /// opened, and it is worth being clear about what that costs: anybody who can
  /// get past the app lock on the owner's device can read the list. It buys
  /// nothing to make the owner retype a long key while a customer is waiting on
  /// the phone, and the key grants reading and nothing else — it cannot change a
  /// subscription, mint a code, or touch anybody's ledger.
  static const ownerKey = 'owner_read_key';

  static const gstDefaultPercent = 'gst_default_percent';
  static const retentionDefaultPercent = 'retention_default_percent';
}

/// What the current plan allows. Built once per subscription change and read
/// by every screen — never re-derived ad hoc.
class Entitlements {
  final bool isPro;
  final int siteLimit;

  const Entitlements({required this.isPro, required this.siteLimit});

  const Entitlements.free() : isPro = false, siteLimit = AppConfig.freeSiteLimit;
  const Entitlements.pro() : isPro = true, siteLimit = 1 << 30;

  /// What to start from before a subscription has been read, and what a
  /// signed-out user gets.
  ///
  /// A store build has no paid tier — see [AppConfig.store] — so nothing in it
  /// is ever locked. Deriving that here rather than at each of the fifteen
  /// `entitlements.something` call sites is what keeps the two builds from
  /// drifting apart.
  static Entitlements get initial =>
      AppConfig.isStoreBuild ? const Entitlements.pro() : const Entitlements.free();

  bool canAddSite(int currentLiveSites) => isPro || currentLiveSites < siteLimit;

  bool calculator(String calcId) => isPro || AppConfig.freeCalculatorIds.contains(calcId);

  bool get customFormula => isPro;
  bool get exportPdf => isPro;
  bool get exportExcel => isPro;
  bool get reports => isPro;
  bool get billing => isPro;
  bool get inventory => isPro;
  bool get measurements => isPro;
  bool get documents => isPro;
  bool get alerts => isPro;
  bool get backup => isPro;

  /// Human-readable reason shown on the paywall sheet.
  static const lockedCopy = {
    'site': 'Free plan covers 2 sites. Upgrade to Pro for unlimited sites.',
    'calculator': 'This calculator is part of Pro. Basic Calculator and Rectangle Area stay free forever.',
    'formula': 'Custom Formula Builder is a Pro feature.',
    'export': 'PDF and Excel export are Pro features.',
    'reports': 'The Reports suite is a Pro feature.',
    'billing': 'RA Billing & Payments are Pro features.',
    'inventory': 'Inventory & Stock tracking is a Pro feature.',
    'measurements': 'Measurement Book is a Pro feature.',
    'documents': 'Documents & Photo vault is a Pro feature.',
    'alerts': 'Smart Alerts are a Pro feature.',
    'backup': 'Backup & Restore is a Pro feature.',
  };
}
