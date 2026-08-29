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

  // ---- pricing -------------------------------------------------------------
  /// ₹3,999 per month, stored in paise.
  static const proMonthlyPaise = 399900;
  static const currency = 'INR';

  /// Free tier: how many live sites, and which calculators.
  static const freeSiteLimit = 2;
  static const freeCalculatorIds = {'basic', 'area_rectangle'};

  /// One-time Pro trial a user may self-start from the paywall.
  static const trialDays = 3;

  static const monthOptions = [1, 3, 6, 12];

  /// Multi-month discount (kept simple and honest: no fake MRP).
  static int grossPaiseFor(int months) => proMonthlyPaise * months;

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

  // There are deliberately no keys here for the UPI id, the payee name, the
  // Razorpay key or the payment mode. They used to exist, and a settings row is
  // editable by whoever holds the device: pointing the UPI id at your own handle,
  // paying yourself ₹1 and submitting that reference granted Pro, because an
  // offline check can only confirm that *a* reference was entered. The payment
  // destination is publisher config and lives in the binary — see AppConfig and
  // PaySetup.publisher(). Do not reintroduce it as a setting.

  static const otpMode = 'otp_mode'; // demo | firebase
  static const lastBackupAt = 'last_backup_at';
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
