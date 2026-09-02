/// Recycle bin — deleted sites, held before they are gone for good.
///
/// A delete in SITEBAHI is a soft delete: the site and all its days and entries
/// are stamped `deleted_at` and vanish from every list, but the rows stay. This
/// screen is the one place they can be brought back — or, deliberately and with
/// a confirmation, erased for good.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class RecycleBinPage extends StatefulWidget {
  const RecycleBinPage({super.key});

  @override
  State<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends State<RecycleBinPage> {
  bool _loading = true;
  List<Site> _sites = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    // try/finally for the flag: this page is a full-screen LoadingState until the
    // list arrives, so a throw here left it spinning for ever with no way to see
    // the bin or to empty it.
    try {
      final list = await context.read<AppState>().sitesRepo.recycleBin();
      if (!mounted) return;
      setState(() => _sites = list);
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not read the recycle bin. Go back and open it '
            'again.', error: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _restore(Site s) async {
    try {
      await context.read<AppState>().restoreSite(s.id);
    } catch (_) {
      if (mounted) showSnack(context, '${s.name} could not be restored. Try again.', error: true);
      return;
    }
    if (!mounted) return;
    showSnack(context, '${s.name} restored.');
    await _load();
  }

  Future<void> _purge(Site s) async {
    final ok = await confirm(
      context,
      title: 'Erase ${s.name} for good?',
      message: 'Every day, entry, bill and payment recorded against this site goes, '
          'and so do its workers, materials, machinery, photos and files. Anything '
          'you marked company-wide stays. This cannot be undone — not even by '
          'restoring a backup taken after now.',
      yes: 'Erase forever',
      destructive: true,
    );
    if (!ok || !mounted) return;
    // Said plainly on failure rather than silently: the person has just agreed to
    // lose the site for good, so "erased" must not appear over a site that is
    // still there.
    try {
      await context.read<AppState>().purgeSite(s.id);
    } catch (_) {
      if (mounted) {
        showSnack(context, '${s.name} could not be erased. Nothing was lost — try again.',
            error: true);
      }
      return;
    }
    if (!mounted) return;
    showSnack(context, '${s.name} erased.');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recycle bin')),
      body: _loading
          ? const LoadingState()
          : _sites.isEmpty
              ? const EmptyState(
                  icon: Icons.delete_outline_rounded,
                  title: 'Recycle bin is empty',
                  message: 'Sites you delete wait here so a mistake can be undone. '
                      'Nothing is here right now.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
                  children: [
                    PageBody(
                      maxWidth: 820,
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(11),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(color: Tint.info(context), borderRadius: R.rInput),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline_rounded, size: 16, color: Tint.onInfo(context)),
                                Gap.s,
                                Expanded(
                                  child: Text(
                                    'Restoring brings a site back with all its data. Erasing '
                                    'removes it permanently.',
                                    style: Theme.of(context).textTheme.labelMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final s in _sites) ...[
                            _BinRow(site: s, onRestore: () => _restore(s), onPurge: () => _purge(s)),
                            Gap.s,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _BinRow extends StatelessWidget {
  final Site site;
  final VoidCallback onRestore;
  final VoidCallback onPurge;
  const _BinRow({required this.site, required this.onRestore, required this.onPurge});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return SbCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(site.name, style: th.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  [
                    if ((site.city ?? '').isNotEmpty) site.city!,
                    if (site.projectValuePaise > 0) Fmt.moneyShort(site.projectValuePaise),
                  ].join(' • '),
                  style: th.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Restore',
            onPressed: onRestore,
            icon: const Icon(Icons.restore_rounded, color: AppColor.success),
          ),
          IconButton(
            tooltip: 'Erase forever',
            onPressed: onPurge,
            icon: const Icon(Icons.delete_forever_outlined, color: AppColor.danger),
          ),
        ],
      ),
    );
  }
}
