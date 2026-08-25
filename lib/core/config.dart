/// SITEBAHI configuration — everything you might want to change lives here.
///
/// Values that must not be hard-coded into a shipped binary (your UPI id,
/// Razorpay keys) default to empty and are read from the `settings` table at
/// runtime, so you can set them from Settings ▸ Payment Setup without a rebuild.
/// A `--dart-define` supplies the fallback for CI builds.
library;

class AppConfig {
  const AppConfig._();

  static const appName = 'SITEBAHI';
  static const appTagline = 'Know Every Site. Control Every Rupee.';
  static const appVersion = '1.0.0';
  static const supportEmail = 'support@sitebahi.app';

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

  // ---- payment defaults (override in Settings ▸ Payment setup) ------------
  //
  // Subscription money lands in this UPI account. The payer's app shows the
  // name the *bank* has on the account — no app can change that — and for this
  // handle that name is "Saami Masi", which is what should appear.
  //
  // A build can point somewhere else without touching this file:
  //   flutter build apk --release --dart-define=SITEBAHI_UPI_VPA=other@bank
  // and whatever is saved in Settings ▸ Payment setup beats both.
  static const defaultUpiVpa =
      String.fromEnvironment('SITEBAHI_UPI_VPA', defaultValue: 'samimasi5088@okaxis');
  static const defaultUpiPayeeName =
      String.fromEnvironment('SITEBAHI_UPI_NAME', defaultValue: 'Saami Masi');
  static const defaultRazorpayKeyId = String.fromEnvironment('SITEBAHI_RZP_KEY_ID');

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

  static const upiVpa = 'upi_vpa';
  static const upiPayeeName = 'upi_payee_name';
  static const razorpayKeyId = 'razorpay_key_id';
  static const paymentMode = 'payment_mode'; // upi_direct | razorpay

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
