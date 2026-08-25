/// Settings — the screen that decides how the rest of the app behaves.
///
/// Four blocks matter more than the rest:
///
///  * **Payment setup** writes the UPI id, payee name, Razorpay key and mode
///    that [PaySetup.load] reads at checkout. Nothing about collecting money is
///    compiled into the binary, so the owner can change where payments land
///    without a new build.
///  * **Defaults** feed the alert engine (abnormal-spend multiplier, delay
///    grace, low-stock) and billing (GST, retention). Editing them here changes
///    every future calculation, never a past one.
///  * **Backup** is a real SQLite snapshot, not a settings dump. Restore
///    replaces the live ledger, so it is gated behind a typed confirmation.
///  * **Sign-in mode** is honest about Demo OTP: it works fully offline, and the
///    screen says exactly what it does instead of implying real SMS.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/backup.dart';
import '../../services/payments.dart';
import '../../ui/widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PageBody(
            maxWidth: 900,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Appearance(),
                Gap.l,
                const _Formats(),
                Gap.l,
                const _Defaults(),
                Gap.l,
                const _PaymentSetup(),
                Gap.l,
                const _SignIn(),
                Gap.l,
                const _Data(),
                Gap.l,

                const SectionTitle('More', icon: Icons.more_horiz_rounded, padding: EdgeInsets.only(bottom: 8)),
                _Row(
                  icon: Icons.workspace_premium_outlined,
                  title: app.isPro ? 'Your Pro plan' : 'Upgrade to Pro',
                  value: app.isPro ? '${app.subscription?.daysLeft ?? 0} days left' : Fmt.money(AppConfig.proMonthlyPaise),
                  onTap: () => Navigator.pushNamed(context, Routes.plans),
                ),
                _Row(
                  icon: Icons.info_outline_rounded,
                  title: 'About ${AppConfig.appName}',
                  value: AppConfig.appVersion,
                  onTap: () => Navigator.pushNamed(context, Routes.about),
                ),
                Gap.l,
                Center(
                  child: Text(
                    '${AppConfig.appName} ${AppConfig.appVersion}  •  ${AppConfig.appTagline}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// building blocks
// ---------------------------------------------------------------------------

/// One settings row. [value] sits on the right for a tap-to-edit row; pass
/// [trailing] instead for a switch or anything interactive.
class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? tone;

  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: R.rInput,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: tone ?? AppColor.primaryDark),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: th.textTheme.titleSmall?.copyWith(color: tone)),
                  if (subtitle != null) Text(subtitle!, style: th.textTheme.labelSmall),
                ],
              ),
            ),
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  value!,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: th.textTheme.bodyMedium?.copyWith(color: AppColor.muted),
                ),
              ),
            if (trailing != null) trailing!,
            if (onTap != null && trailing == null)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.chevron_right_rounded, size: 20, color: AppColor.faint),
              ),
          ],
        ),
      ),
    );
  }
}

/// A titled card that stacks [_Row]s with hairlines between them.
class _Block extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Widget> children;
  final Widget? footer;

  const _Block({
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title, subtitle: subtitle, icon: icon, padding: const EdgeInsets.only(bottom: 8)),
        SbCard(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 12, endIndent: 12),
                children[i],
              ],
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: DefaultTextStyle.merge(
                    style: Theme.of(context).textTheme.labelSmall ?? const TextStyle(),
                    child: footer!,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// appearance
// ---------------------------------------------------------------------------

class _Appearance extends StatelessWidget {
  const _Appearance();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return _Block(
      title: 'Look and feel',
      icon: Icons.palette_outlined,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.brightness_6_outlined, size: 19, color: AppColor.primaryDark),
                  Gap.m,
                  Text('Theme', style: Theme.of(context).textTheme.titleSmall),
                ],
              ),
              Gap.s,
              ChipRow<ThemeMode>(
                padding: EdgeInsets.zero,
                value: app.themeMode,
                options: const [
                  (ThemeMode.system, 'Match device'),
                  (ThemeMode.light, 'Day'),
                  (ThemeMode.dark, 'Night'),
                ],
                onChanged: app.setThemeMode,
              ),
              Gap.s,
              Text(
                'Night mode is easier on the eyes for late-evening entries on site.',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// formats
// ---------------------------------------------------------------------------

class _Formats extends StatelessWidget {
  const _Formats();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final metric = app.pref(SKey.unitSystem, 'metric') != 'imperial';

    return _Block(
      title: 'Units and numbers',
      subtitle: 'How quantities and money are shown',
      icon: Icons.straighten_outlined,
      children: [
        _Row(
          icon: Icons.square_foot_outlined,
          title: 'Measurement system',
          subtitle: metric ? 'Metres, kilograms, cubic metres' : 'Feet, pounds, cubic feet',
          value: metric ? 'Metric' : 'Imperial',
          onTap: () async {
            final pick = await showActionSheet<String>(
              context,
              title: 'Measurement system',
              actions: const [
                SheetAction(value: 'metric', label: 'Metric', icon: Icons.straighten_outlined, note: 'm, kg, m³ — Indian standard'),
                SheetAction(value: 'imperial', label: 'Imperial', icon: Icons.square_foot_outlined, note: 'ft, lb, ft³'),
              ],
            );
            if (pick != null) await app.setPref(SKey.unitSystem, pick);
          },
        ),
        _Row(
          icon: Icons.currency_rupee_rounded,
          title: 'Currency',
          subtitle: 'Amounts use the Indian lakh–crore grouping',
          value: '₹  INR',
        ),
        _Row(
          icon: Icons.event_outlined,
          title: 'Date format',
          subtitle: 'Used on screen and in exports',
          value: Fmt.dateNum(DateTime.now().millisecondsSinceEpoch),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// defaults that drive alerts and billing
// ---------------------------------------------------------------------------

class _Defaults extends StatelessWidget {
  const _Defaults();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final mult = double.tryParse(app.pref(SKey.abnormalMultiplier)) ?? AppConfig.abnormalExpenseMultiplier;
    final grace = int.tryParse(app.pref(SKey.delayGraceDays)) ?? AppConfig.delayGraceDays;
    final gst = double.tryParse(app.pref(SKey.gstDefaultPercent, '18')) ?? 18;
    final ret = double.tryParse(app.pref(SKey.retentionDefaultPercent, '5')) ?? 5;
    final lowStock = app.prefFlag(SKey.lowStockAlerts, fallback: true);

    return _Block(
      title: 'Watch and warn',
      subtitle: 'When the app should raise a flag',
      icon: Icons.notifications_active_outlined,
      children: [
        _Row(
          icon: Icons.trending_up_rounded,
          title: 'Abnormal spend alert',
          subtitle: 'Flag a day that costs more than this × the site average',
          value: '${Fmt.qty(mult)}×',
          onTap: () => _number(
            context,
            app,
            key: SKey.abnormalMultiplier,
            title: 'Abnormal spend multiplier',
            label: 'Multiplier',
            initial: Fmt.qty(mult),
            helper: 'A day is flagged once it crosses this many times the site\'s '
                'running daily average. 2.5 catches real jumps without shouting '
                'every time cement arrives.',
            suffix: '×',
            min: 1.2,
            max: 20,
          ),
        ),
        _Row(
          icon: Icons.schedule_rounded,
          title: 'Delay grace period',
          subtitle: 'Days past the target date before a site is called delayed',
          value: '$grace days',
          onTap: () => _number(
            context,
            app,
            key: SKey.delayGraceDays,
            title: 'Delay grace period',
            label: 'Days',
            initial: '$grace',
            helper: 'Site work slips by a few days routinely. Nothing is marked '
                'delayed until it is this far past the target end date.',
            suffix: 'days',
            min: 0,
            max: 180,
            integer: true,
          ),
        ),
        _Row(
          icon: Icons.inventory_2_outlined,
          title: 'Low stock alerts',
          subtitle: 'Warn when a material falls below its reorder level',
          trailing: Switch(
            value: lowStock,
            onChanged: (v) => app.setPref(SKey.lowStockAlerts, v ? '1' : '0'),
          ),
        ),
        _Row(
          icon: Icons.receipt_long_outlined,
          title: 'Default GST',
          subtitle: 'Pre-filled on new RA bills',
          value: '${Fmt.qty(gst)} %',
          onTap: () => _number(
            context,
            app,
            key: SKey.gstDefaultPercent,
            title: 'Default GST',
            label: 'Per cent',
            initial: Fmt.qty(gst),
            helper: 'Construction work is commonly 18%. You can still change it '
                'on any individual bill.',
            suffix: '%',
            min: 0,
            max: 40,
          ),
        ),
        _Row(
          icon: Icons.savings_outlined,
          title: 'Default retention',
          subtitle: 'Held back on each bill until handover',
          value: '${Fmt.qty(ret)} %',
          onTap: () => _number(
            context,
            app,
            key: SKey.retentionDefaultPercent,
            title: 'Default retention',
            label: 'Per cent',
            initial: Fmt.qty(ret),
            helper: 'The share of every certified bill the client holds back. '
                'Usually 5%, released after the defect liability period.',
            suffix: '%',
            min: 0,
            max: 25,
          ),
        ),
      ],
    );
  }

  /// One numeric editor for all of the above. Clamped on save so a typo cannot
  /// silence the alert engine (a 0× multiplier would flag every single day).
  static Future<void> _number(
    BuildContext context,
    AppState app, {
    required String key,
    required String title,
    required String label,
    required String initial,
    required String helper,
    required double min,
    required double max,
    String? suffix,
    bool integer = false,
  }) async {
    final c = TextEditingController(text: initial);
    final ok = await showFormSheet<bool>(
      context,
      title: title,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: c,
            label: label,
            suffixText: suffix,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            formatters: [DecimalFormatter(decimals: integer ? 0 : 2)],
            helper: 'Between ${Fmt.qty(min)} and ${Fmt.qty(max)}',
            action: TextInputAction.done,
            onSubmitted: (_) => Navigator.pop(ctx, true),
          ),
          Gap.m,
          Text(helper, style: Theme.of(ctx).textTheme.labelSmall),
          Gap.l,
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final raw = double.tryParse(c.text.trim());
    if (raw == null) return;
    final clamped = raw < min ? min : (raw > max ? max : raw);
    await app.setPref(key, integer ? '${clamped.round()}' : Fmt.qty(clamped));
  }
}

// ---------------------------------------------------------------------------
// payment setup
// ---------------------------------------------------------------------------

class _PaymentSetup extends StatelessWidget {
  const _PaymentSetup();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    // Nothing saved means the build's own default is in force, which is what
    // checkout will actually use — so that is what this screen must show.
    // Reporting "Not set" while payments work would be a lie in both directions.
    final savedVpa = app.pref(SKey.upiVpa).trim();
    final vpa = savedVpa.isEmpty ? AppConfig.defaultUpiVpa.trim() : savedVpa;
    final builtIn = savedVpa.isEmpty && vpa.isNotEmpty;
    final savedPayee = app.pref(SKey.upiPayeeName).trim();
    final payee = savedPayee.isEmpty ? AppConfig.defaultUpiPayeeName.trim() : savedPayee;
    final rzp = app.pref(SKey.razorpayKeyId).trim().isEmpty
        ? AppConfig.defaultRazorpayKeyId.trim()
        : app.pref(SKey.razorpayKeyId).trim();
    final mode = app.pref(SKey.paymentMode, 'upi_direct');
    final vpaOk = PaySetup.validVpa(vpa);

    return _Block(
      title: 'Payment setup',
      subtitle: 'Where subscription money lands',
      icon: Icons.account_balance_outlined,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, size: 14, color: AppColor.faint),
              Gap.s,
              const Expanded(
                child: Text(
                  'About the name buyers see: a UPI app shows the name your bank '
                  'has registered against the UPI id — the app can only request a '
                  'display name, not set it. To show a business name instead of '
                  'your own, ask your bank for a merchant UPI id '
                  '(yourfirm@hdfcbank) or use a gateway checkout.',
                ),
              ),
            ],
          ),
        ],
      ),
      children: [
        _Row(
          icon: Icons.qr_code_2_rounded,
          title: 'UPI id',
          subtitle: vpa.isEmpty
              ? 'Not set — buyers cannot pay yet'
              : !vpaOk
                  ? 'Looks wrong — expected name@bank'
                  : builtIn
                      ? 'Built in to this build. Google Pay, PhonePe, Paytm and QR all use it.'
                      : 'Google Pay, PhonePe, Paytm and QR all use this',
          value: vpa.isEmpty ? 'Add' : vpa,
          tone: vpa.isEmpty || !vpaOk ? AppColor.danger : null,
          onTap: () => _editPayment(context, app),
        ),
        _Row(
          icon: Icons.badge_outlined,
          title: 'Display name requested',
          subtitle: 'Sent as a hint to the payer\'s UPI app',
          value: payee.isEmpty ? AppConfig.appName : payee,
          onTap: () => _editPayment(context, app),
        ),
        _Row(
          icon: Icons.credit_card_outlined,
          title: 'Card and net banking',
          subtitle: rzp.isEmpty
              ? 'Off — needs a Razorpay key. UPI works without one.'
              : 'On via Razorpay key ${_mask(rzp)}',
          value: rzp.isEmpty ? 'Off' : 'On',
          onTap: () => _editPayment(context, app),
        ),
        _Row(
          icon: Icons.alt_route_rounded,
          title: 'Preferred method',
          subtitle: 'What checkout offers first',
          value: mode == 'razorpay' ? 'Gateway' : 'UPI direct',
          onTap: () async {
            final pick = await showActionSheet<String>(
              context,
              title: 'Preferred method',
              actions: const [
                SheetAction(
                  value: 'upi_direct',
                  label: 'UPI direct',
                  icon: Icons.qr_code_2_rounded,
                  note: 'Straight to your bank, no commission',
                ),
                SheetAction(
                  value: 'razorpay',
                  label: 'Gateway',
                  icon: Icons.credit_card_outlined,
                  note: 'Cards and net banking, needs a Razorpay key',
                ),
              ],
            );
            if (pick != null) await app.setPref(SKey.paymentMode, pick);
          },
        ),
      ],
    );
  }

  static String _mask(String key) =>
      key.length <= 8 ? key : '${key.substring(0, 8)}…${key.substring(key.length - 3)}';

  static Future<void> _editPayment(BuildContext context, AppState app) async {
    // Prefilled with whatever is in force, saved or built in. Opening this sheet
    // and pressing Save must not quietly wipe the default that was working.
    String effective(String key, String fallback) {
      final saved = app.pref(key).trim();
      return saved.isEmpty ? fallback.trim() : saved;
    }

    final vpa = TextEditingController(text: effective(SKey.upiVpa, AppConfig.defaultUpiVpa));
    final payee =
        TextEditingController(text: effective(SKey.upiPayeeName, AppConfig.defaultUpiPayeeName));
    final rzp =
        TextEditingController(text: effective(SKey.razorpayKeyId, AppConfig.defaultRazorpayKeyId));

    final ok = await showFormSheet<bool>(
      context,
      title: 'Payment setup',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: vpa,
            label: 'Your UPI id',
            hint: 'yourname@okhdfcbank',
            autofocus: true,
            capitalization: TextCapitalization.none,
            keyboardType: TextInputType.emailAddress,
            helper: 'Money reaches this account directly. No gateway takes a cut.',
          ),
          Gap.m,
          SbField(
            controller: payee,
            label: 'Display name to request',
            hint: AppConfig.appName,
            capitalization: TextCapitalization.words,
            helper: 'Most UPI apps override this with your bank\'s registered name.',
          ),
          Gap.m,
          SbField(
            controller: rzp,
            label: 'Razorpay key id',
            hint: 'rzp_live_…  (optional)',
            capitalization: TextCapitalization.none,
            helper: 'Only needed for cards and net banking. Leave blank for UPI only.',
          ),
          Gap.m,
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: AppColor.warningTint, borderRadius: R.rInput),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 15, color: AppColor.warning),
                Gap.s,
                Expanded(
                  child: Text(
                    'Never put a Razorpay secret key here. Only the public key id '
                    '(rzp_live_… or rzp_test_…) belongs in an app that people install.',
                    style: Theme.of(ctx).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          Gap.l,
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final v = vpa.text.trim();
    if (v.isNotEmpty && !PaySetup.validVpa(v)) {
      showSnack(context, 'That UPI id does not look right. Expected something like name@okhdfcbank.', error: true);
      return;
    }
    await app.setPref(SKey.upiVpa, v);
    await app.setPref(SKey.upiPayeeName, payee.text.trim());
    await app.setPref(SKey.razorpayKeyId, rzp.text.trim());
    if (context.mounted) showSnack(context, 'Payment setup saved.');
  }
}

// ---------------------------------------------------------------------------
// sign-in
// ---------------------------------------------------------------------------

class _SignIn extends StatelessWidget {
  const _SignIn();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final demo = app.pref(SKey.otpMode, 'demo') != 'firebase';
    final u = app.user;

    return _Block(
      title: 'Sign-in',
      icon: Icons.verified_user_outlined,
      footer: Text(
        demo
            ? 'Demo OTP works with no internet and no SMS bill: the code is derived '
                'from the phone number itself and shown on the sign-in screen. Good '
                'for using and testing the app. Switch to Firebase once you add '
                'google-services.json and an iOS plist, and real SMS takes over.'
            : 'Firebase mode sends a real SMS. If the credentials are missing the '
                'sign-in screen will say so rather than let anyone in.',
      ),
      children: [
        _Row(
          icon: Icons.sms_outlined,
          title: 'OTP delivery',
          subtitle: demo ? 'Offline demo code' : 'Real SMS via Firebase',
          value: demo ? 'Demo' : 'Firebase',
          onTap: () async {
            final pick = await showActionSheet<String>(
              context,
              title: 'OTP delivery',
              actions: const [
                SheetAction(
                  value: 'demo',
                  label: 'Demo code',
                  icon: Icons.wifi_off_rounded,
                  note: 'No internet needed, no SMS cost',
                ),
                SheetAction(
                  value: 'firebase',
                  label: 'Real SMS',
                  icon: Icons.cell_tower_rounded,
                  note: 'Needs Firebase credentials in the build',
                ),
              ],
            );
            if (pick != null) await app.setPref(SKey.otpMode, pick);
          },
        ),
        if (u != null)
          _Row(
            icon: u.phone != null ? Icons.smartphone_rounded : Icons.mail_outline_rounded,
            title: 'Signed in as',
            subtitle: u.name.isEmpty ? 'Name not set' : u.name,
            value: u.phone != null ? '+91 ${u.phone}' : u.email,
            onTap: () => Navigator.pushNamed(context, Routes.profile),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// data
// ---------------------------------------------------------------------------

class _Data extends StatefulWidget {
  const _Data();

  @override
  State<_Data> createState() => _DataState();
}

class _DataState extends State<_Data> {
  bool _busy = false;
  List<File> _backups = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await Backup.list();
    if (mounted) setState(() => _backups = list);
  }

  Future<void> _run(Future<BackupResult> Function() job) async {
    setState(() => _busy = true);
    final r = await job();
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.message, error: !r.ok);
    await _load();
  }

  Future<void> _backupNow() async {
    await _run(Backup.createAndSend);
    if (!mounted) return;
    await context.read<AppState>().setPref(SKey.lastBackupAt, '${DateTime.now().millisecondsSinceEpoch}');
  }

  Future<void> _copyFolder() async {
    final dir = await Backup.folder();
    if (!mounted) return;
    await Clipboard.setData(ClipboardData(text: dir));
    if (!mounted) return;
    showSnack(context, 'Folder path copied:\n$dir');
  }

  Future<void> _restoreFlow() async {
    final picked = await Backup.pick();
    if (!mounted) return;
    if (picked == null) {
      final saved = _backups;
      if (saved.isEmpty) {
        showSnack(
          context,
          'No file chosen. On this device, copy a .db backup into the app folder and try again.',
          error: true,
        );
        return;
      }
      final choice = await showActionSheet<File>(
        context,
        title: 'Restore which backup?',
        actions: [
          for (final f in saved.take(8))
            SheetAction(
              value: f,
              label: f.uri.pathSegments.last,
              icon: Icons.restore_page_outlined,
              note: Backup.size(f),
            ),
        ],
      );
      if (choice == null || !mounted) return;
      await _confirmRestore(choice);
      return;
    }
    await _confirmRestore(picked);
  }

  Future<void> _confirmRestore(File file) async {
    final ok = await confirm(
      context,
      title: 'Replace all data?',
      message: 'Everything currently in ${AppConfig.appName} — every site, day, '
          'bill and payment — is replaced by what is inside\n\n'
          '${file.uri.pathSegments.last}\n\n'
          'A copy of your current data is saved first, so this can be undone by '
          'restoring that copy.',
      yes: 'Replace',
      destructive: true,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    final r = await Backup.restore(file);
    if (!mounted) return;
    if (r.ok) {
      // The database object was swapped underneath us — rebuild all app state.
      await context.read<AppState>().boot();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.message, error: !r.ok);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final last = int.tryParse(app.pref(SKey.lastBackupAt));

    return _Block(
      title: 'Your data',
      subtitle: 'It lives on this device, not on a server',
      icon: Icons.storage_outlined,
      footer: Text(
        _backups.isEmpty
            ? 'No backup taken yet. A backup is a single file you can keep in '
                'Drive or on a pen drive and restore on any device.'
            : '${_backups.length} backup${_backups.length == 1 ? '' : 's'} kept on this device. '
                'The newest is ${_backups.first.uri.pathSegments.last} (${Backup.size(_backups.first)}).',
      ),
      children: [
        _Row(
          icon: _busy ? Icons.hourglass_top_rounded : Icons.backup_outlined,
          title: 'Back up now',
          subtitle: last == null ? 'Never backed up' : 'Last backup ${Fmt.ago(last)}',
          value: _busy ? 'Working…' : 'Save',
          onTap: _busy ? null : _backupNow,
        ),
        _Row(
          icon: Icons.restore_rounded,
          title: 'Restore from a backup',
          subtitle: 'Replaces everything on this device',
          tone: AppColor.danger,
          onTap: _busy ? null : _restoreFlow,
        ),
        _Row(
          icon: Icons.delete_outline_rounded,
          title: 'Recycle bin',
          subtitle: 'Deleted sites wait here before being erased',
          onTap: () => Navigator.pushNamed(context, Routes.recycleBin),
        ),
        _Row(
          icon: Icons.folder_open_outlined,
          title: 'Where files are kept',
          subtitle: 'Backups, exports and site photos',
          onTap: _copyFolder,
        ),
      ],
    );
  }
}
