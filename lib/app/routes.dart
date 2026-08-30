/// Route names. Constants only — no imports — so any screen can navigate
/// without pulling in the router and creating an import cycle.
library;

class Routes {
  const Routes._();

  static const splash = '/';
  static const auth = '/auth';
  static const onboarding = '/onboarding';
  static const home = '/home';

  static const siteDetail = '/site';
  static const siteDay = '/site/day';
  static const attendance = '/site/day/attendance';
  static const siteTotal = '/site/total';
  static const siteReport = '/site/report';

  /// Per-site records. Each takes the site id as its route argument.
  static const modules = '/site/records';
  static const labour = '/site/labour';
  static const materials = '/site/materials';
  static const machinery = '/site/machinery';
  static const workItems = '/site/work';
  static const measurements = '/site/measurements';
  static const billing = '/site/billing';
  static const payments = '/site/payments';
  static const issues = '/site/issues';
  static const documents = '/site/documents';

  static const calculators = '/calc';
  static const calculator = '/calc/one';
  static const calcHistory = '/calc/history';

  static const reports = '/reports';
  static const alerts = '/alerts';
  static const profile = '/profile';
  static const settings = '/settings';
  static const plans = '/plans';
  static const checkout = '/plans/checkout';
  static const recycleBin = '/settings/recycle-bin';
  static const about = '/settings/about';

  /// The privacy policy, rendered from text compiled into the app.
  ///
  /// Both stores demand a reachable policy URL, and that URL is in
  /// [AppConfig.privacyPolicyUrl] for the listing. This route is the same words
  /// offline, because the app is usually offline and "read our policy on the
  /// web" is not an answer on a site with no signal.
  static const privacy = '/settings/privacy';

  /// The publisher's own screen: who signed up, who came back, who paid.
  ///
  /// Reachable only by a long press on the version line at the bottom of
  /// Settings. It is not a visible row because it is not for the person holding
  /// the phone, and it shows nothing out of anybody's ledger — see
  /// lib/features/admin/master_admin.dart.
  static const admin = '/admin';
}
