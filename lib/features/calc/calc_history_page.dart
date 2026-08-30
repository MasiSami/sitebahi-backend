/// Calculator history — every result you chose to keep, plus the running tape of
/// the basic calculator.
///
/// History is local only: it never leaves the device and is capped at 300 unpinned
/// rows by [CalcRepo.log], so it stays a convenience and never grows into a second
/// ledger.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../calc/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'calculators_page.dart' show openCalculatorById, calcGroupIcon;

class CalcHistoryPage extends StatefulWidget {
  const CalcHistoryPage({super.key});

  @override
  State<CalcHistoryPage> createState() => _CalcHistoryPageState();
}

class _CalcHistoryPageState extends State<CalcHistoryPage> {
  List<CalcHistoryEntry> _all = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await context.read<AppState>().calcRepo.history(limit: 200);
    if (mounted) {
      setState(() {
        _all = list;
        _loading = false;
      });
    }
  }

  Future<void> _pin(CalcHistoryEntry e) async {
    await context.read<AppState>().calcRepo.togglePin(e.id, !e.pinned);
    await _load();
  }

  Future<void> _delete(CalcHistoryEntry e) async {
    await context.read<AppState>().calcRepo.deleteHistory(e.id);
    await _load();
  }

  Future<void> _clear() async {
    final pinned = _all.where((e) => e.pinned).length;
    final ok = await confirm(
      context,
      title: 'Clear history?',
      message: pinned == 0
          ? 'All ${_all.length} saved results will be removed.'
          : '${_all.length - pinned} results will be removed. '
              'The $pinned pinned one${pinned == 1 ? '' : 's'} stay.',
      yes: 'Clear',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().calcRepo.clearHistory();
    await _load();
  }

  Future<void> _reopen(CalcHistoryEntry e) async {
    Map<String, String>? initial;
    try {
      final raw = jsonDecode(e.inputsJson);
      if (raw is Map) initial = {for (final k in raw.keys) '$k': '${raw[k]}'};
    } catch (_) {
      initial = null;
    }
    if (!mounted) return;
    await openCalculatorById(context, e.calcId, initial: initial);
    await _load();
  }

  Future<void> _copy(CalcHistoryEntry e) async {
    await Clipboard.setData(ClipboardData(text: e.resultText));
    if (mounted) showSnack(context, 'Copied.');
  }

  @override
  Widget build(BuildContext context) {
    final pinned = _all.where((e) => e.pinned).toList();
    final rest = _all.where((e) => !e.pinned).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculator history'),
        actions: [
          IconButton(
            tooltip: 'Clear history',
            style: Tint.iconAction(context),
            onPressed: _all.isEmpty ? null : _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: _loading
          ? const LoadingState()
          : RefreshWrap(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 40),
                children: [
                  PageBody(
                    maxWidth: 820,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_all.isEmpty)
                          const EmptyState(
                            icon: Icons.history_rounded,
                            title: 'Nothing saved yet',
                            message: 'Tap the bookmark on any calculator to keep its result here. '
                                'The basic calculator saves each answer on its own.',
                          )
                        else ...[
                          if (pinned.isNotEmpty) ...[
                            const SectionTitle(
                              'Pinned',
                              subtitle: 'Kept until you unpin them',
                              icon: Icons.push_pin_outlined,
                              padding: EdgeInsets.only(bottom: 8),
                            ),
                            for (final e in pinned) _row(e),
                            Gap.l,
                          ],
                          if (rest.isNotEmpty) ...[
                            SectionTitle(
                              'Recent',
                              subtitle: '${rest.length} result${rest.length == 1 ? '' : 's'}',
                              icon: Icons.schedule_rounded,
                              padding: const EdgeInsets.only(bottom: 8),
                            ),
                            for (final e in rest) _row(e),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _row(CalcHistoryEntry e) => _HistoryRow(
        entry: e,
        onOpen: () => _reopen(e),
        onPin: () => _pin(e),
        onCopy: () => _copy(e),
        onDelete: () => _delete(e),
      );
}

class _HistoryRow extends StatelessWidget {
  final CalcHistoryEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onPin;
  final VoidCallback onCopy;
  final VoidCallback onDelete;
  const _HistoryRow({
    required this.entry,
    required this.onOpen,
    required this.onPin,
    required this.onCopy,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final def = CalcCatalog.byId(entry.calcId);
    final lines = entry.resultText.split('\n');

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SbCard(
        onTap: onOpen,
        padding: const EdgeInsets.fromLTRB(12, 11, 4, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Tint.primary(context), borderRadius: R.rInput),
              child: Icon(calcGroupIcon(def?.group ?? ''), size: 17, color: Tint.onPrimary(context)),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.title.isEmpty ? (def?.name ?? 'Calculation') : entry.title,
                          style: th.textTheme.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Gap.s,
                      Text(Fmt.ago(entry.createdAt), style: th.textTheme.labelSmall),
                    ],
                  ),
                  const SizedBox(height: 3),
                  for (final l in lines.take(3))
                    Text(
                      l,
                      style: th.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (lines.length > 3)
                    Text('+${lines.length - 3} more', style: th.textTheme.labelSmall),
                ],
              ),
            ),
            Column(
              children: [
                IconButton(
                  tooltip: entry.pinned ? 'Unpin' : 'Pin',
                  visualDensity: VisualDensity.compact,
                  onPressed: onPin,
                  icon: Icon(
                    entry.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                    size: 17,
                    color: entry.pinned ? Tint.onPrimary(context) : Tint.faint(context),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Options',
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (v) => v == 'copy' ? onCopy() : onDelete(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'copy', child: Text('Copy')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
