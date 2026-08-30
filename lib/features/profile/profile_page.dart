/// Profile — who you are, what your business is called, and what the ledger
/// says about it.
///
/// The company block is not decoration: the name, GSTIN and address printed
/// here are the ones stamped on every exported PDF and every RA bill, so this
/// screen is where a report's letterhead is really edited.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    if (u == null) {
      return const Scaffold(body: EmptyState(icon: Icons.person_off_outlined, title: 'Not signed in'));
    }
    final t = app.grandTotal;

    return Scaffold(
      body: RefreshWrap(
        onRefresh: () => app.refreshSites(silent: true),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            PageBody(
              maxWidth: 900,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Identity(user: u),
                  Gap.l,
                  _PlanStrip(app: app),
                  Gap.l,

                  const SectionTitle(
                    'Your business so far',
                    subtitle: 'Every site, added up',
                    icon: Icons.insights_outlined,
                    padding: EdgeInsets.only(bottom: 8),
                  ),
                  SbCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      children: [
                        AutoGrid(
                          minTileWidth: 150,
                          spacing: 14,
                          children: [
                            StatTile(label: 'Sites', value: '${app.liveSiteCount}', icon: Icons.apartment_rounded),
                            StatTile(
                              label: 'Running',
                              value: '${app.activeSiteCount}',
                              icon: Icons.play_circle_outline_rounded,
                              valueColor: Tint.onSuccess(context),
                            ),
                            StatTile(
                              label: 'Days recorded',
                              value: '${t.dayCount}',
                              icon: Icons.calendar_month_outlined,
                            ),
                            StatTile(
                              label: 'Worker days',
                              value: '${t.workerDays}',
                              icon: Icons.groups_2_outlined,
                            ),
                          ],
                        ),
                        const Divider(height: 22),
                        MoneyRow(label: 'Spent', paise: t.investedPaise, icon: Icons.south_west_rounded),
                        MoneyRow(label: 'Received', paise: t.receivedPaise, icon: Icons.north_east_rounded),
                        const Divider(height: 14),
                        MoneyRow(
                          label: t.profitPaise >= 0 ? 'In hand' : 'Short by',
                          paise: t.profitPaise,
                          bold: true,
                          color: t.profitPaise >= 0 ? Tint.onSuccess(context) : Tint.onDanger(context),
                          note: 'Received minus spent, across every site',
                        ),
                      ],
                    ),
                  ),
                  Gap.l,

                  SectionTitle(
                    'Business details',
                    subtitle: 'Printed on every report and bill',
                    icon: Icons.storefront_outlined,
                    padding: const EdgeInsets.only(bottom: 8),
                    trailing: TextButton.icon(
                      onPressed: () => editCompanyFlow(context),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                    ),
                  ),
                  _CompanyCard(user: u),
                  Gap.l,

                  const SectionTitle('Go to', icon: Icons.explore_outlined, padding: EdgeInsets.only(bottom: 8)),
                  _Link(
                    icon: Icons.summarize_outlined,
                    title: 'Reports',
                    subtitle: 'Daily, labour, material, billing, profit — PDF and Excel',
                    onTap: () => Navigator.pushNamed(context, Routes.reports),
                    locked: !app.entitlements.reports,
                  ),
                  _Link(
                    icon: Icons.notifications_none_rounded,
                    title: 'Alerts',
                    subtitle: app.unreadAlerts == 0 ? 'Nothing needs attention' : '${app.unreadAlerts} unread',
                    onTap: () => Navigator.pushNamed(context, Routes.alerts),
                    badge: app.unreadAlerts,
                  ),
                  _Link(
                    icon: Icons.calculate_outlined,
                    title: 'Calculators',
                    subtitle: 'Concrete, steel, tiles, rate analysis, EMI and more',
                    onTap: () => Navigator.pushNamed(context, Routes.calculators),
                  ),
                  _Link(
                    icon: Icons.settings_outlined,
                    title: 'Settings',
                    subtitle: 'Theme, payment setup, backup, recycle bin',
                    onTap: () => Navigator.pushNamed(context, Routes.settings),
                  ),
                  Gap.xl,

                  const SectionTitle('Account', icon: Icons.shield_outlined, padding: EdgeInsets.only(bottom: 8)),
                  _Link(
                    icon: Icons.logout_rounded,
                    title: 'Sign out',
                    subtitle: 'Your data stays on this device',
                    onTap: () => _signOut(context, app),
                  ),
                  _Link(
                    icon: Icons.delete_forever_outlined,
                    title: 'Delete my account',
                    subtitle: 'Removes the account and everything in it',
                    tone: AppColor.danger,
                    onTap: () => _deleteAccount(context, app),
                  ),
                  Gap.l,
                  Center(
                    child: Text('${AppConfig.appName} ${AppConfig.appVersion}',
                        style: Theme.of(context).textTheme.labelSmall),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _signOut(BuildContext context, AppState app) async {
    final ok = await confirm(
      context,
      title: 'Sign out?',
      message: 'Nothing is deleted. Sign in with the same number or Google '
          'account to pick up exactly where you left off.',
      yes: 'Sign out',
    );
    if (!ok || !context.mounted) return;
    await app.signOut();
    if (context.mounted) {
      Navigator.pushNamedAndRemoveUntil(context, Routes.auth, (_) => false);
    }
  }

  static Future<void> _deleteAccount(BuildContext context, AppState app) async {
    final ok = await confirm(
      context,
      title: 'Delete this account?',
      message: 'The account, its subscription and its payment records are erased '
          'from this device. Site data stays until you uninstall or clear it from '
          'Settings.\n\nThis cannot be undone.',
      yes: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    // Second gate: account deletion is the one irreversible action in the app.
    final sure = await confirm(
      context,
      title: 'Really delete?',
      message: 'Last check — this removes your sign-in and your Pro plan with it.',
      yes: 'Yes, delete',
      no: 'Keep my account',
      destructive: true,
    );
    if (!sure || !context.mounted) return;
    await app.deleteAccount();
    if (context.mounted) {
      Navigator.pushNamedAndRemoveUntil(context, Routes.auth, (_) => false);
    }
  }
}

// ---------------------------------------------------------------------------

class _Identity extends StatelessWidget {
  final UserAccount user;
  const _Identity({required this.user});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
      child: Row(
        children: [
          Avatar(user.initials, size: 56),
          Gap.l,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user.name.isEmpty ? 'Add your name' : user.name, style: th.textTheme.titleLarge),
                const SizedBox(height: 2),
                Text(
                  user.phone != null ? '+91 ${user.phone}' : (user.email ?? '—'),
                  style: th.textTheme.bodyMedium,
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    TagChip(
                      user.authProvider == 'google' ? 'Google' : 'Mobile',
                      icon: user.authProvider == 'google' ? Icons.g_mobiledata_rounded : Icons.smartphone_rounded,
                    ),
                    TagChip('Joined ${Fmt.dateShort(user.createdAt)}', icon: Icons.event_outlined),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit profile',
            onPressed: () => editProfileFlow(context),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
    );
  }
}

class _PlanStrip extends StatelessWidget {
  final AppState app;
  const _PlanStrip({required this.app});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final pro = app.isPro;
    final days = app.subscription?.daysLeft ?? 0;

    return SbCard(
      onTap: () => Navigator.pushNamed(context, Routes.plans),
      color: pro ? Tint.primary(context) : null,
      borderColor: pro ? AppColor.primary.withValues(alpha: .3) : null,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Row(
        children: [
          Icon(pro ? Icons.workspace_premium_rounded : Icons.lock_outline_rounded,
              size: 22, color: pro ? Tint.onPrimary(context) : Tint.faint(context)),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(pro ? 'Pro' : 'Free plan', style: th.textTheme.titleSmall),
                    if (pro) ...[Gap.s, const ProChip()],
                  ],
                ),
                Text(
                  pro
                      ? '$days day${days == 1 ? '' : 's'} left • ends ${Fmt.date(app.subscription?.expiresAt)}'
                      : '${app.liveSiteCount} of ${AppConfig.freeSiteLimit} sites used • '
                          '${Fmt.money(AppConfig.proMonthlyPaise)}/month unlocks everything',
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: Tint.faint(context)),
        ],
      ),
    );
  }
}

class _CompanyCard extends StatelessWidget {
  final UserAccount user;
  const _CompanyCard({required this.user});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    // Blank and null both mean "not filled in" — a cleared field is stored as ''.
    String? set(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    final rows = <(IconData, String, String?)>[
      (Icons.business_rounded, 'Business name', set(user.companyName)),
      (Icons.call_outlined, 'Phone', set(user.companyPhone)),
      (Icons.alternate_email_rounded, 'Email', set(user.companyEmail)),
      (Icons.receipt_long_outlined, 'GSTIN', set(user.companyGstin)),
      (Icons.place_outlined, 'Address', set(user.companyAddress)),
    ];

    return SbCard(
      onTap: () => editCompanyFlow(context),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          for (final r in rows) ...[
            if (r != rows.first) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(r.$1, size: 16, color: Tint.faint(context)),
                  Gap.m,
                  SizedBox(
                    width: 96,
                    child: Text(r.$2, style: th.textTheme.labelMedium),
                  ),
                  Expanded(
                    child: Text(
                      r.$3 ?? 'Not set',
                      style: th.textTheme.bodyMedium?.copyWith(
                        color: r.$3 == null ? Tint.faint(context) : null,
                        fontStyle: r.$3 == null ? FontStyle.italic : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? tone;
  final bool locked;
  final int badge;

  const _Link({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.tone,
    this.locked = false,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final ink = tone == null ? null : Tint.inkOf(context, tone!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SbCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: ink ?? Tint.onPrimary(context)),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(title, style: th.textTheme.titleSmall?.copyWith(color: ink)),
                      if (locked) ...[Gap.s, const ProChip()],
                    ],
                  ),
                  Text(subtitle, style: th.textTheme.labelSmall),
                ],
              ),
            ),
            if (badge > 0)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: AppColor.dangerDeep, borderRadius: R.rChip),
                child: Text('$badge',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            Icon(Icons.chevron_right_rounded, size: 20, color: Tint.faint(context)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// edit sheets
// ---------------------------------------------------------------------------

/// Name and photo initials. Kept separate from the company sheet so the two
/// things people confuse — "my name" and "my firm's name" — are never in the
/// same form.
Future<void> editProfileFlow(BuildContext context) async {
  final app = context.read<AppState>();
  final u = app.user;
  if (u == null) return;
  final name = TextEditingController(text: u.name);

  final saved = await showFormSheet<bool>(
    context,
    title: 'Your name',
    builder: (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbField(controller: name, label: 'Full name', hint: 'Ramesh Patel', autofocus: true),
        Gap.m,
        Text(
          u.phone != null
              ? 'Signed in with +91 ${u.phone}. The number cannot be changed here — '
                  'sign in with the new number instead and your sites stay on this device.'
              : 'Signed in with ${u.email}.',
          style: Theme.of(c).textTheme.labelSmall,
        ),
        Gap.l,
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
      ],
    ),
  );
  if (saved != true) return;
  await app.saveProfile(name: name.text.trim());
}

Future<void> editCompanyFlow(BuildContext context) async {
  final app = context.read<AppState>();
  final u = app.user;
  if (u == null) return;

  final name = TextEditingController(text: u.companyName);
  final phone = TextEditingController(text: u.companyPhone ?? '');
  final email = TextEditingController(text: u.companyEmail ?? '');
  final gstin = TextEditingController(text: u.companyGstin ?? '');
  final address = TextEditingController(text: u.companyAddress ?? '');

  final saved = await showFormSheet<bool>(
    context,
    title: 'Business details',
    builder: (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SbField(
          controller: name,
          label: 'Business name',
          hint: 'Patel Constructions',
          autofocus: true,
          capitalization: TextCapitalization.words,
        ),
        Gap.m,
        SbField(controller: phone, label: 'Phone', hint: '98765 43210', keyboardType: TextInputType.phone),
        Gap.m,
        SbField(
          controller: email,
          label: 'Email',
          hint: 'accounts@example.com',
          keyboardType: TextInputType.emailAddress,
          capitalization: TextCapitalization.none,
        ),
        Gap.m,
        SbField(
          controller: gstin,
          label: 'GSTIN',
          hint: '24ABCDE1234F1Z5',
          capitalization: TextCapitalization.characters,
          helper: 'Optional. Printed on bills when set.',
        ),
        Gap.m,
        SbField(controller: address, label: 'Address', hint: 'Office address', maxLines: 3),
        Gap.l,
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
      ],
    ),
  );
  if (saved != true) return;

  // Empty strings, not nulls: `UserAccount.copyWith` treats null as "leave it
  // alone", so clearing a field has to send something.
  await app.saveProfile(
    companyName: name.text.trim(),
    companyPhone: phone.text.trim(),
    companyEmail: email.text.trim(),
    companyGstin: gstin.text.trim().toUpperCase(),
    companyAddress: address.text.trim(),
  );
}
