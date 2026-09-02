/// Settings — the screen that decides how the rest of the app behaves.
///
/// Three blocks matter more than the rest:
///
///  * **Defaults** feed the alert engine (abnormal-spend multiplier, delay
///    grace, low-stock) and billing (GST, retention). Editing them here changes
///    every future calculation, never a past one.
///  * **Backup** is a real SQLite snapshot, not a settings dump. Restore
///    replaces the live ledger, so it is gated behind a typed confirmation.
///  * **Your account** shows the signed-in account, nothing about anybody else,
///    and the app-lock PIN. It replaced a "Sign-in" block whose only control was
///    an OTP-delivery picker for an OTP that was never verified.
///
/// There is deliberately no "Payment setup" block. Where subscription money
/// lands is publisher config compiled into the build ([PaySetup.publisher]) —
/// showing it here exposed the publisher's UPI id and legal name to every user,
/// and letting it be *edited* here was a payment bypass.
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
import '../../features/auth/app_lock.dart';
import '../../features/auth/change_password.dart';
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
                const _SignIn(),
                Gap.l,
                const _Data(),
                Gap.l,

                const SectionTitle('More', icon: Icons.more_horiz_rounded, padding: EdgeInsets.only(bottom: 8)),
                // No price row in a store build: it has no paid tier at all, so
                // "Upgrade to Pro" would be an offer with nothing behind it.
                if (!AppConfig.isStoreBuild)
                  _Row(
                    icon: Icons.workspace_premium_outlined,
                    title: app.isPro ? 'Your Pro plan' : 'Upgrade to Pro',
                    value: app.isPro
                        ? '${app.subscription?.daysLeft ?? 0} days left'
                        : Fmt.money(AppConfig.proMonthlyPaise),
                    onTap: () => Navigator.pushNamed(context, Routes.plans),
                  ),
                _Row(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Privacy policy',
                  onTap: () => Navigator.pushNamed(context, Routes.privacy),
                ),
                _Row(
                  icon: Icons.info_outline_rounded,
                  title: 'About ${AppConfig.appName}',
                  value: AppConfig.appVersion,
                  onTap: () => Navigator.pushNamed(context, Routes.about),
                ),
                Gap.l,
                // The publisher's own door. A long press, not a row, because the
                // list of who signed up and who paid is not for the person holding
                // the phone, and a visible "Master admin" row on a customer's
                // device is an invitation to poke at it. Nothing behind it can
                // open a ledger or change a plan — see features/admin.
                Center(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () => Navigator.pushNamed(context, Routes.admin),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                      child: Text(
                        '${AppConfig.appName} ${AppConfig.appVersion}  •  ${AppConfig.appTagline}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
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
    // [tone] arrives as a semantic colour and is used as ink twice over — a 19px
    // glyph and the row title — so it has to be resolved, not used raw.
    final ink = tone == null ? null : Tint.inkOf(context, tone!);
    return InkWell(
      onTap: onTap,
      borderRadius: R.rInput,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: ink ?? Tint.onPrimary(context)),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: th.textTheme.titleSmall?.copyWith(color: ink)),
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
                  style: th.textTheme.bodyMedium?.copyWith(color: Tint.muted(context)),
                ),
              ),
            if (trailing != null) trailing!,
            if (onTap != null && trailing == null)
              Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.chevron_right_rounded, size: 20, color: Tint.faint(context)),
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
                  Icon(Icons.brightness_6_outlined, size: 19, color: Tint.onPrimary(context)),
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
// account and app lock
// ---------------------------------------------------------------------------

/// Who is signed in, and the PIN that stands in front of the ledger.
///
/// There is no "OTP delivery" picker here any more. It offered Demo (a code
/// derived from the phone number and printed on the sign-in screen) or Firebase
/// (never implemented), so both settings verified precisely nothing and the
/// choice was between two kinds of theatre. The app lock below is the control
/// that actually keeps somebody else out of the ledger, so it is the one that
/// gets the row.
class _SignIn extends StatefulWidget {
  const _SignIn();

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  /// Whether the signed-in account has a password yet. Held in state rather than
  /// asked for inside build() because build() runs on every AppState change, and
  /// re-querying on each of those would put a database read behind every repaint
  /// of this page. Refreshed after the sheet closes, which is the only thing that
  /// can change the answer.
  bool? _hasPassword;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final app = context.read<AppState>();
    final id = app.user?.id;
    if (id == null) return;
    final has = await app.accounts.hasPassword(id);
    if (mounted) setState(() => _hasPassword = has);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    final locked = app.lockEnabled;
    // The password row is for email accounts. An account that predates them is
    // still offered the row — "Not set yet" — because setting one is exactly
    // what it needs.
    final showPassword = u != null && (u.email ?? '').isNotEmpty;

    return _Block(
      title: 'Your account',
      icon: Icons.verified_user_outlined,
      footer: Text(
        locked
            ? 'The PIN is asked for every time ${AppConfig.appName} opens, and again if '
                'the app has been in the background for more than 30 seconds. It is a '
                'lock on the app, not encryption of the file — keep the device locked '
                'too. Forgetting it cannot be undone from inside the app, so keep a '
                'backup.'
            : 'Your password is what proves the account is yours, and it never leaves '
                'this device in a readable form. The app lock is a separate thing: it is '
                'what stops somebody who is already holding the unlocked phone from '
                'opening the ledger. Set a PIN if the device is ever in somebody '
                'else\'s hands.',
      ),
      children: [
        if (u != null)
          _Row(
            icon: u.phone != null ? Icons.smartphone_rounded : Icons.mail_outline_rounded,
            title: 'Signed in as',
            subtitle: u.name.isEmpty ? 'Name not set' : u.name,
            value: u.phone != null ? '+91 ${u.phone}' : u.email,
            onTap: () => Navigator.pushNamed(context, Routes.profile),
          ),
        if (showPassword)
          _Row(
            icon: Icons.password_rounded,
            title: 'Password',
            subtitle: _hasPassword == false
                ? 'Anybody who knows your email can sign in — set one'
                : 'Asked for every time you log in',
            value: _hasPassword == false ? 'Not set' : 'Change',
            tone: _hasPassword == false ? AppColor.danger : null,
            onTap: () async {
              final changed = await showChangePasswordSheet(context);
              await _refresh();
              if (!changed || !context.mounted) return;
              showSnack(context, 'Password changed. Use the new one next time you log in.');
            },
          ),
        _Row(
          icon: locked ? Icons.lock_rounded : Icons.lock_open_rounded,
          title: 'App lock',
          subtitle: locked ? '6-digit PIN on every launch' : 'Anyone holding this device can open it',
          value: locked ? 'On' : 'Off',
          tone: locked ? AppColor.success : null,
          onTap: () async {
            final changed = await showAppLockSheet(context);
            if (!changed || !context.mounted) return;
            showSnack(context, app.lockEnabled ? 'App lock is on.' : 'App lock is off.');
          },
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
    // Backup and share both touch the disk and the share sheet, and either can
    // throw outright rather than answering a failed BackupResult. Left bare, that
    // stuck this row on "Working…" for good, with no message and no way to press
    // it again.
    final BackupResult r;
    try {
      r = await job();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'That did not finish. Check there is space on the '
            'device and try again.', error: true);
      }
      return;
    }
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
          'restoring that copy.\n\n'
          'Photos and files are not inside a backup. The ones on this device stay '
          'where they are, and anything the backup refers to that is not here will '
          'show as missing.',
      yes: 'Replace',
      destructive: true,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    // The most important guard in this file. `Backup.restore` swaps the database
    // out from under the running app and `boot()` builds everything back on top
    // of it; a throw in either used to freeze this screen on "Working…" at the
    // exact moment the person had just replaced all of their data and had no way
    // to tell whether it had worked. Reopening the app re-boots from whatever is
    // on disk, which is why that is the instruction.
    final BackupResult r;
    try {
      r = await Backup.restore(file);
      if (r.ok && mounted) {
        // The database object was swapped underneath us — rebuild all app state.
        await context.read<AppState>().boot();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'The restore did not finish cleanly. Close '
            '${AppConfig.appName} and open it again to see what is there.',
            error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.message, error: !r.ok);
    await _load();
  }

  /// "Erase all site data" — the thing the Profile screen's delete-account copy
  /// promises exists here.
  ///
  /// Deliberately not offered as one tap. It is the most destructive button in the
  /// app that is not an uninstall: unlike the recycle bin nothing waits anywhere
  /// afterwards, and unlike a restore no rollback copy is written, because the
  /// person asking for this is asking for the data to be gone rather than moved.
  /// So it says what survives, points at Back up now, and asks twice.
  Future<void> _eraseFlow() async {
    final ok = await confirm(
      context,
      title: 'Erase all site data?',
      message: 'Every site, day, entry, labour and material record, bill, payment '
          'and photo on this device is deleted. The recycle bin does not catch '
          'this and there is no undo.\n\n'
          'Your sign-in, your plan and your backup files are kept — so if you might '
          'want any of this back, close this and press Back up now first. A backup '
          'brings the ledger back but not the photos, which are never inside one.',
      yes: 'Continue',
      no: 'Cancel',
      destructive: true,
    );
    if (!ok || !mounted) return;

    final sure = await confirm(
      context,
      title: 'Really erase everything?',
      message: 'Last check. This cannot be undone from inside ${AppConfig.appName}.',
      yes: 'Yes, erase it all',
      no: 'Keep my data',
      destructive: true,
    );
    if (!sure || !mounted) return;

    setState(() => _busy = true);
    // Guarded like every other await behind a busy flag on this screen: a throw
    // here would freeze the row on "Working…" at the moment the person had just
    // asked for all of their data to be deleted, with nothing on screen to say
    // whether any of it went.
    try {
      await context.read<AppState>().eraseSiteData();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'The erase did not finish. Close ${AppConfig.appName} '
            'and open it again to see what is left.', error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, 'All site data erased.');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final last = int.tryParse(app.pref(SKey.lastBackupAt));
    final kept = _backups.isEmpty
        ? 'No backup taken yet. A backup is a single file you can keep in Drive or '
            'on a pen drive and restore on any device.'
        : '${_backups.length} backup${_backups.length == 1 ? '' : 's'} kept on this device. '
            'The newest is ${_backups.first.uri.pathSegments.last} (${Backup.size(_backups.first)}).';

    return _Block(
      title: 'Your data',
      subtitle: 'It lives on this device, not on a server',
      icon: Icons.storage_outlined,
      footer: Text(
        // The "not inside it" sentence is not a detail. A backup is one SQLite
        // snapshot, and every screen that offers a destructive button points at
        // this one as the way back — so somebody who believes their photos are in
        // that file will press those buttons expecting the photos to return.
        '$kept'
        '\n\nIt holds the ledger — every site, day, entry, bill and payment. The '
        'photos and files you attached are not inside it; keep those yourself if '
        'they matter.',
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
        _Row(
          icon: Icons.delete_sweep_outlined,
          title: 'Erase all site data',
          subtitle: 'Keeps your sign-in and plan, removes every site',
          tone: AppColor.danger,
          onTap: _busy ? null : _eraseFlow,
        ),
      ],
    );
  }
}
