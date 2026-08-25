/// The four-tab shell.
///
/// Below 900 px the destinations sit in a bottom bar, thumb-first, the way a
/// site engineer holds a phone. At 900 px and up they move to a permanent rail
/// on the left and the content gets the rest of the width — same screens, same
/// state, no separate desktop code path.
///
/// The tabs are kept alive in an [IndexedStack] rather than rebuilt on every
/// switch. That is what makes tab changes instant: the sites grid does not
/// re-query, and a half-typed calculator input survives a trip to Settings.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../features/calc/calculators_page.dart';
import '../features/profile/profile_page.dart';
import '../features/settings/settings_page.dart';
import '../features/sites/sites_page.dart';
import '../ui/widgets.dart';
import 'routes.dart';
import 'state.dart';

class _Tab {
  final String label;
  final IconData icon;
  final IconData active;
  final String title;
  const _Tab(this.label, this.icon, this.active, this.title);
}

const _tabs = <_Tab>[
  _Tab('Sites', Icons.apartment_outlined, Icons.apartment_rounded, 'Sites'),
  _Tab('Calculate', Icons.calculate_outlined, Icons.calculate_rounded, 'Calculators'),
  _Tab('Profile', Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  _Tab('Settings', Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
];

class AppShell extends StatefulWidget {
  /// Which tab to land on. Used by deep links (`/home` with arguments).
  final int initialIndex;
  const AppShell({super.key, this.initialIndex = 0});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late int _index = widget.initialIndex.clamp(0, _tabs.length - 1);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Two things are checked once the first frame is on screen, so nothing
    // blocks the shell from appearing: whether the plan has lapsed while the
    // app was closed, and whether any site now deserves an alert.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final app = context.read<AppState>();
      await app.refreshEntitlements();
      await app.runAlertRules();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    // Coming back from the background is the moment an expired subscription
    // must stop working, and the moment a new day may have started.
    final app = context.read<AppState>();
    app.refreshEntitlements();
    app.refreshSites(silent: true);
  }

  void _go(int i) {
    if (i == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final app = context.watch<AppState>();

    final body = IndexedStack(
      index: _index,
      children: const [
        SitesPage(),
        CalculatorsPage(),
        ProfilePage(),
        SettingsPage(),
      ],
    );

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            _SideRail(index: _index, onSelect: _go, unread: app.unreadAlerts),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  _DesktopBar(title: _tabs[_index].title, unread: app.unreadAlerts),
                  const Divider(height: 1),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: _BottomBar(index: _index, onSelect: _go),
    );
  }
}

// ---------------------------------------------------------------------------
// phone
// ---------------------------------------------------------------------------

class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const _BottomBar({required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? AppColor.dSurface : AppColor.surface,
        border: Border(top: BorderSide(color: dark ? AppColor.dBorder : AppColor.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: _BottomItem(
                    tab: _tabs[i],
                    selected: i == index,
                    onTap: () => onSelect(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomItem extends StatelessWidget {
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;
  const _BottomItem({required this.tab, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColor.primaryDark : AppColor.faint;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(selected ? tab.active : tab.icon, size: 23, color: color),
          const SizedBox(height: 3),
          Text(
            tab.label,
            style: TextStyle(
              fontSize: 11,
              height: 1,
              color: color,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// desktop / tablet
// ---------------------------------------------------------------------------

class _SideRail extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  final int unread;
  const _SideRail({required this.index, required this.onSelect, required this.unread});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Bp.expanded;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: wide ? 216 : 76,
      color: dark ? AppColor.dSurface : AppColor.surface,
      child: Column(
        children: [
          const SizedBox(height: 18),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 0),
            child: Row(
              mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: AppColor.primary, borderRadius: BorderRadius.circular(9)),
                  child: const Center(
                    child: Text('SB',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                ),
                if (wide) ...[
                  Gap.m,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppConfig.appName,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(letterSpacing: .5)),
                        Text('v${AppConfig.appVersion}', style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          for (var i = 0; i < _tabs.length; i++)
            _RailItem(tab: _tabs[i], selected: i == index, expanded: wide, onTap: () => onSelect(i)),
          const Spacer(),
          _RailAction(
            icon: Icons.summarize_outlined,
            label: 'Reports',
            expanded: wide,
            onTap: () => Navigator.pushNamed(context, Routes.reports),
          ),
          _RailAction(
            icon: Icons.notifications_none_rounded,
            label: 'Alerts',
            expanded: wide,
            badge: unread,
            onTap: () => Navigator.pushNamed(context, Routes.alerts),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final _Tab tab;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;
  const _RailItem({required this.tab, required this.selected, required this.expanded, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColor.primaryDark : AppColor.muted;
    final child = expanded
        ? Row(
            children: [
              Icon(selected ? tab.active : tab.icon, size: 20, color: color),
              Gap.m,
              Text(tab.label,
                  style: TextStyle(
                      fontSize: 13.5, color: color, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
            ],
          )
        : Column(
            children: [
              Icon(selected ? tab.active : tab.icon, size: 21, color: color),
              const SizedBox(height: 2),
              Text(tab.label, style: TextStyle(fontSize: 9.5, color: color)),
            ],
          );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 8, vertical: 3),
      child: Material(
        color: selected ? AppColor.primaryTint : Colors.transparent,
        borderRadius: R.rInput,
        child: InkWell(
          onTap: onTap,
          borderRadius: R.rInput,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 4, vertical: expanded ? 11 : 9),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _RailAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool expanded;
  final VoidCallback onTap;
  final int badge;
  const _RailAction({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.onTap,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final dot = badge > 0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 8, vertical: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: R.rInput,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 4, vertical: 10),
          child: expanded
              ? Row(
                  children: [
                    Icon(icon, size: 19, color: AppColor.muted),
                    Gap.m,
                    Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: AppColor.muted))),
                    if (dot) _Badge(badge),
                  ],
                )
              : Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Icon(icon, size: 20, color: AppColor.muted),
                    if (dot) Positioned(right: -6, top: -6, child: _Badge(badge)),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final int count;
  const _Badge(this.count);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: AppColor.danger, borderRadius: R.rChip),
        child: Text(
          count > 99 ? '99+' : '$count',
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      );
}

class _DesktopBar extends StatelessWidget {
  final String title;
  final int unread;
  const _DesktopBar({required this.title, required this.unread});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          Gap.m,
          if (app.isPro) const ProChip() else const TagChip('Free plan', icon: Icons.lock_outline_rounded),
          const Spacer(),
          if (!app.isPro)
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, Routes.plans),
              icon: const Icon(Icons.workspace_premium_outlined, size: 17),
              label: const Text('Go Pro'),
            ),
          Gap.s,
          IconButton(
            tooltip: 'Reports',
            onPressed: () => Navigator.pushNamed(context, Routes.reports),
            icon: const Icon(Icons.summarize_outlined),
          ),
          IconButton(
            tooltip: unread == 0 ? 'Alerts' : '$unread unread alerts',
            onPressed: () => Navigator.pushNamed(context, Routes.alerts),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_none_rounded),
                if (unread > 0) Positioned(right: -4, top: -4, child: _Badge(unread)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
