/// The router and the app root.
///
/// Named routes only — Navigator 1.0. Deep-linkable screens take their argument
/// as a plain value (`Navigator.pushNamed(context, Routes.siteDetail,
/// arguments: siteId)`) so no screen needs to import another screen's file to
/// navigate to it. Route names live in [Routes], which imports nothing.
///
/// Boot is handled declaratively by [_Gate] rather than by pushing routes from
/// an initializer: the gate watches [AppState.stage] and shows the splash, the
/// error, the sign-in, onboarding or the shell. That way a sign-out or a
/// restore-from-backup lands on the right screen without any navigation code.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../calc/catalog.dart';
import '../data/account_repo.dart';
import '../features/alerts/alerts_page.dart';
import '../features/auth/auth_page.dart';
import '../features/billing/checkout_page.dart';
import '../features/billing/plans_page.dart';
import '../features/calc/calc_history_page.dart';
import '../features/calc/calculators_page.dart';
import '../features/modules/billing_page.dart';
import '../features/modules/documents_page.dart';
import '../features/modules/issues_page.dart';
import '../features/modules/labour_page.dart';
import '../features/modules/machinery_page.dart';
import '../features/modules/materials_page.dart';
import '../features/modules/measurements_page.dart';
import '../features/modules/module_hub.dart';
import '../features/modules/payments_page.dart';
import '../features/modules/work_items_page.dart';
import '../features/profile/profile_page.dart';
import '../features/reports/reports_page.dart';
import '../features/reports/site_report_page.dart';
import '../features/settings/about_page.dart';
import '../features/settings/recycle_bin_page.dart';
import '../features/settings/settings_page.dart';
import '../features/sites/attendance_page.dart';
import '../features/sites/day_page.dart';
import '../features/sites/site_detail_page.dart';
import '../features/sites/site_total_page.dart';
import '../ui/widgets.dart';
import 'routes.dart';
import 'shell.dart';
import 'state.dart';

class SiteBahiApp extends StatelessWidget {
  const SiteBahiApp({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: app.themeMode,
      home: const _Gate(),
      onGenerateRoute: _onGenerateRoute,
      // A stray unknown route must not black-screen the app.
      onUnknownRoute: (s) => MaterialPageRoute(builder: (_) => _NotFound(name: s.name ?? '?')),
    );
  }
}

// ---------------------------------------------------------------------------
// routing
// ---------------------------------------------------------------------------

Route<dynamic>? _onGenerateRoute(RouteSettings s) {
  final args = s.arguments;

  Route<T> page<T>(Widget child, {bool fullscreen = false}) => MaterialPageRoute<T>(
        settings: s,
        fullscreenDialog: fullscreen,
        builder: (_) => child,
      );

  switch (s.name) {
    case Routes.splash:
    case Routes.home:
      return page(const _Gate());

    case Routes.auth:
      return page(const AuthPage());
    case Routes.onboarding:
      return page(const OnboardingPage());

    // ---- sites -----------------------------------------------------------
    case Routes.siteDetail:
      final id = _stringArg(args);
      return id == null ? _bad(s, 'site') : page(SiteDetailPage(siteId: id));
    case Routes.siteDay:
      final id = _stringArg(args);
      return id == null ? _bad(s, 'day') : page(DayPage(dayId: id));
    case Routes.attendance:
      final id = _stringArg(args);
      return id == null ? _bad(s, 'day') : page<bool>(AttendancePage(dayId: id));
    case Routes.siteTotal:
      final id = _stringArg(args);
      return id == null ? _bad(s, 'site') : page(SiteTotalPage(siteId: id));
    case Routes.siteReport:
      final id = _stringArg(args);
      return id == null ? _bad(s, 'site') : page(SiteReportPage(siteId: id));

    // ---- per-site records ------------------------------------------------
    // Every one of these takes the site id as its argument, so one guard
    // covers the lot.
    case Routes.modules:
    case Routes.labour:
    case Routes.materials:
    case Routes.machinery:
    case Routes.workItems:
    case Routes.measurements:
    case Routes.billing:
    case Routes.payments:
    case Routes.issues:
      final id = _stringArg(args);
      if (id == null) return _bad(s, 'site');
      return page(switch (s.name) {
        Routes.labour => LabourPage(siteId: id),
        Routes.materials => MaterialsPage(siteId: id),
        Routes.machinery => MachineryPage(siteId: id),
        Routes.workItems => WorkItemsPage(siteId: id),
        Routes.measurements => MeasurementsPage(siteId: id),
        Routes.billing => BillingPage(siteId: id),
        Routes.payments => PaymentsPage(siteId: id),
        Routes.issues => IssuesPage(siteId: id),
        _ => ModuleHubPage(siteId: id),
      });

    // Attachments take a site and, when opened from a day, that day too.
    case Routes.documents:
      final id = _stringArg(args);
      if (id == null) return _bad(s, 'site');
      return page(DocumentsPage(
        siteId: id,
        dayId: args is Map && args['dayId'] is String ? args['dayId'] as String : null,
      ));

    // ---- calculators -----------------------------------------------------
    case Routes.calculators:
      return page(const CalculatorsPage());
    case Routes.calculator:
      // Argument is a calculator id. The catalog resolves it; an unknown id
      // lands on the catalog rather than on an error.
      final id = _stringArg(args);
      final def = id == null ? null : CalcCatalog.byId(id);
      return def == null ? page(const CalculatorsPage()) : page(calcScreenFor(def));
    case Routes.calcHistory:
      return page(const CalcHistoryPage());

    // ---- money -----------------------------------------------------------
    case Routes.plans:
      return page(const PlansPage());
    case Routes.checkout:
      // Checkout cannot be reached without a quote — the price is never
      // recomputed on this screen, it is carried in.
      if (args is! PaymentQuote) return _bad(s, 'payment');
      return page<bool>(CheckoutPage(quote: args), fullscreen: true);

    // ---- the rest --------------------------------------------------------
    case Routes.reports:
      return page(ReportsPage(siteId: _stringArg(args)));
    case Routes.alerts:
      return page(const AlertsPage());
    case Routes.profile:
      return page(const _Standalone(title: 'Profile', child: ProfilePage()));
    case Routes.settings:
      return page(const _Standalone(title: 'Settings', child: SettingsPage()));
    case Routes.recycleBin:
      return page(const RecycleBinPage());
    case Routes.about:
      return page(const AboutPage());
  }
  return null;
}

String? _stringArg(Object? args) {
  if (args is String && args.trim().isNotEmpty) return args;
  if (args is Map && args['id'] is String) return args['id'] as String;
  return null;
}

/// A named route arrived without the argument it needs — a programming error,
/// so it says which one is missing instead of crashing.
Route<dynamic> _bad(RouteSettings s, String what) => MaterialPageRoute(
      settings: s,
      builder: (_) => Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.link_off_rounded,
          title: 'Nothing to show',
          message: 'This screen needs a $what to open. Go back and pick one from the list.',
        ),
      ),
    );

/// Profile and Settings are tabs in the shell, but they are also pushed from
/// links elsewhere. Pushed, they need their own app bar.
class _Standalone extends StatelessWidget {
  final String title;
  final Widget child;
  const _Standalone({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: child,
      );
}

class _NotFound extends StatelessWidget {
  final String name;
  const _NotFound({required this.name});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.help_outline_rounded,
          title: 'Screen not found',
          message: 'There is no screen at "$name".',
          actionLabel: 'Go home',
          onAction: () => Navigator.pushNamedAndRemoveUntil(context, Routes.home, (_) => false),
        ),
      );
}

// ---------------------------------------------------------------------------
// boot gate
// ---------------------------------------------------------------------------

class _Gate extends StatefulWidget {
  const _Gate();

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    if (app.stage == BootStage.cold) {
      WidgetsBinding.instance.addPostFrameCallback((_) => app.boot());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    return switch (app.stage) {
      BootStage.cold || BootStage.opening => const SplashScreen(),
      BootStage.failed => Scaffold(
          body: ErrorState(
            title: 'Could not open your data',
            message: app.bootError ?? 'Unknown error',
            onRetry: app.boot,
          ),
        ),
      BootStage.ready => switch (app.landing) {
          Landing.auth => const AuthPage(),
          Landing.onboarding => const OnboardingPage(),
          Landing.home => const AppShell(),
        },
    };
  }
}
