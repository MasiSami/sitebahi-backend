/// Site issues and tasks — what is stuck, and who has to unstick it.
///
/// One table holds both, separated by [Issue.kind]. An issue is a problem found
/// on site; a task is work someone has to do. They share priority, assignee and
/// a due date, so splitting them into two tables would only duplicate code.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../ui/widgets.dart';

const _priorities = <(String, String)>[
  ('critical', 'Critical'),
  ('high', 'High'),
  ('medium', 'Medium'),
  ('low', 'Low'),
];

const _statuses = <(String, String)>[
  ('open', 'Open'),
  ('in_progress', 'In progress'),
  ('resolved', 'Resolved'),
  ('closed', 'Closed'),
];

String _priorityLabel(String p) => _priorities.where((e) => e.$1 == p).map((e) => e.$2).firstOrNull ?? p;
String _statusLabel(String s) => _statuses.where((e) => e.$1 == s).map((e) => e.$2).firstOrNull ?? s;

Color _priorityColor(BuildContext context, String p) => switch (p) {
      'critical' => AppColor.danger,
      'high' => AppColor.warning,
      'medium' => AppColor.info,
      _ => Tint.muted(context),
    };

bool _isDone(String status) => status == 'resolved' || status == 'closed';

class IssuesPage extends StatefulWidget {
  final String siteId;
  const IssuesPage({super.key, required this.siteId});

  @override
  State<IssuesPage> createState() => _IssuesPageState();
}

class _IssuesPageState extends State<IssuesPage> {
  static const _repo = IssueRepo();

  List<Issue> _rows = const [];
  String _kind = 'all'; // all | issue | task
  bool _showDone = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _repo.list(
      siteId: widget.siteId,
      kind: _kind == 'all' ? null : _kind,
      openOnly: !_showDone,
    );
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _edit({Issue? existing, String kind = 'issue'}) async {
    final saved = await showFormSheet<Issue>(
      context,
      title: existing != null
          ? 'Edit'
          : kind == 'task'
              ? 'New task'
              : 'Report an issue',
      builder: (_) => _IssueForm(siteId: widget.siteId, existing: existing, kind: existing?.kind ?? kind),
    );
    if (saved == null) return;
    await _repo.save(saved);
    await _load();
    if (mounted) showSnack(context, existing == null ? 'Added.' : 'Saved.');
  }

  Future<void> _menu(Issue i) async {
    final choice = await showActionSheet<String>(
      context,
      title: i.title,
      actions: [
        if (!_isDone(i.status))
          SheetAction(
            icon: Icons.check_circle_outline_rounded,
            label: i.kind == 'task' ? 'Mark done' : 'Mark resolved',
            value: 'resolve',
          ),
        if (i.status == 'open')
          const SheetAction(icon: Icons.timelapse_rounded, label: 'Mark in progress', value: 'in_progress'),
        if (_isDone(i.status))
          const SheetAction(icon: Icons.replay_rounded, label: 'Reopen', value: 'open'),
        const SheetAction(icon: Icons.edit_outlined, label: 'Edit', value: 'edit'),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'edit':
        await _edit(existing: i);
      case 'resolve':
        await _repo.setStatus(i.id, 'resolved');
        await _load();
        if (mounted) {
          showSnack(
            context,
            _showDone ? 'Closed off.' : 'Closed off — turn on “Show closed” to see it again.',
          );
        }
      case 'in_progress':
      case 'open':
        await _repo.setStatus(i.id, choice);
        await _load();
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Delete “${i.title}”?',
          message: 'It disappears from this list and from the site reports.',
          yes: 'Delete',
          destructive: true,
        );
        if (ok) {
          await _repo.softDelete(i.id);
          await _load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = context.watch<AppState>().siteById(widget.siteId);
    final open = _rows.where((i) => !_isDone(i.status)).length;
    final overdue = _rows.where((i) => i.overdue).length;
    final critical = _rows.where((i) => i.priority == 'critical' && !_isDone(i.status)).length;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Issues & Tasks'),
            if (site != null)
              Text(site.name, style: Theme.of(context).textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _showDone ? 'Hide closed' : 'Show closed',
            onPressed: () {
              setState(() => _showDone = !_showDone);
              _load();
            },
            icon: Icon(_showDone ? Icons.visibility_off_outlined : Icons.history_rounded),
          ),
        ],
      ),
      body: RefreshWrap(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SbCard(
                    child: AutoGrid(
                      minTileWidth: 110,
                      spacing: 10,
                      children: [
                        StatTile(label: 'Open', value: '$open', valueSize: 16),
                        StatTile(
                          label: 'Critical',
                          value: '$critical',
                          valueSize: 16,
                          valueColor: critical > 0 ? Tint.onDanger(context) : null,
                        ),
                        StatTile(
                          label: 'Overdue',
                          value: '$overdue',
                          valueSize: 16,
                          valueColor: overdue > 0 ? Tint.onWarning(context) : null,
                        ),
                        StatTile(label: 'Listed', value: '${_rows.length}', valueSize: 16),
                      ],
                    ),
                  ),
                  Gap.m,
                  ChipRow<String>(
                    options: const [('all', 'Everything'), ('issue', 'Issues'), ('task', 'Tasks')],
                    value: _kind,
                    onChanged: (v) {
                      setState(() => _kind = v);
                      _load();
                    },
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_rows.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.report_problem_outlined,
                      title: _showDone ? 'Nothing here' : 'Nothing open',
                      message: 'Log a shortage, a design query, a safety problem — anything that '
                          'holds the site up. Give it a due date and it shows as overdue when it slips.',
                      actionLabel: 'Report an issue',
                      onAction: () => _edit(),
                    )
                  else
                    for (final i in _rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _IssueRow(entry: i, onTap: () => _menu(i)),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.small(
            heroTag: 'add-task',
            tooltip: 'New task',
            backgroundColor: Tint.info(context),
            foregroundColor: Tint.onInfo(context),
            elevation: 0,
            onPressed: () => _edit(kind: 'task'),
            child: const Icon(Icons.checklist_rounded),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'add-issue',
            onPressed: () => _edit(),
            icon: const Icon(Icons.report_problem_outlined),
            label: const Text('Issue'),
          ),
        ],
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  final Issue entry;
  final VoidCallback onTap;
  const _IssueRow({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final done = _isDone(entry.status);
    final c = done ? AppColor.success : _priorityColor(context, entry.priority);

    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: R.rInput),
            child: Icon(
              done
                  ? Icons.check_rounded
                  : entry.kind == 'task'
                      ? Icons.checklist_rounded
                      : Icons.report_problem_outlined,
              size: 18,
              color: Tint.inkOf(context, c),
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: th.textTheme.titleSmall?.copyWith(
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? Tint.muted(context) : null,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if ((entry.description ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(entry.description!.trim(), style: th.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _Tag(_priorityLabel(entry.priority), c),
                    _Tag(_statusLabel(entry.status), done ? AppColor.success : Tint.muted(context)),
                    if (entry.dueDate != null)
                      _Tag(
                        entry.overdue ? 'overdue ${Fmt.dateNum(entry.dueDate)}' : 'due ${Fmt.dateNum(entry.dueDate)}',
                        entry.overdue ? AppColor.danger : Tint.muted(context),
                      ),
                    if ((entry.assignee ?? '').trim().isNotEmpty) _Tag(entry.assignee!.trim(), AppColor.info),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: R.rChip),
        child: Text(text,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Tint.inkOf(context, color))),
      );
}

// ---------------------------------------------------------------------------

class _IssueForm extends StatefulWidget {
  final String siteId;
  final Issue? existing;
  final String kind;
  const _IssueForm({required this.siteId, this.existing, required this.kind});

  @override
  State<_IssueForm> createState() => _IssueFormState();
}

class _IssueFormState extends State<_IssueForm> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _assignee = TextEditingController();

  late String _kind;
  late String _priority;
  late String _status;
  int? _due;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? widget.kind;
    _priority = e?.priority ?? 'medium';
    _status = e?.status ?? 'open';
    _due = e?.dueDate;
    if (e != null) {
      _title.text = e.title;
      _desc.text = e.description ?? '';
      _assignee.text = e.assignee ?? '';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _assignee.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final e = widget.existing;
    Navigator.pop(
      context,
      Issue(
        id: e?.id ?? newId(),
        siteId: widget.siteId,
        kind: _kind,
        title: _title.text.trim(),
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        priority: _priority,
        status: _status,
        assignee: _assignee.text.trim().isEmpty ? null : _assignee.text.trim(),
        dueDate: _due,
        // Resolving through the form should stamp the same way the list does.
        resolvedAt: _isDone(_status) ? (e?.resolvedAt ?? nowMs()) : null,
        createdAt: e?.createdAt ?? nowMs(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChipRow<String>(
              options: const [('issue', 'A problem on site'), ('task', 'Something to do')],
              value: _kind,
              onChanged: (v) => setState(() => _kind = v),
            ),
            Gap.s,
            SbField(
              controller: _title,
              label: _kind == 'task' ? 'What has to be done' : 'What is the problem',
              hint: _kind == 'task' ? 'Get the slab checked by the engineer' : 'Cement short by 40 bags',
              icon: Icons.short_text_rounded,
              autofocus: widget.existing == null,
              capitalization: TextCapitalization.sentences,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Say what it is' : null,
            ),
            Gap.s,
            SbField(
              controller: _desc,
              label: 'Details (optional)',
              maxLines: 3,
              icon: Icons.notes_rounded,
              capitalization: TextCapitalization.sentences,
            ),
            Gap.s,
            Text('Priority', style: Theme.of(context).textTheme.labelMedium),
            ChipRow<String>(
              options: _priorities,
              value: _priority,
              onChanged: (v) => setState(() => _priority = v),
            ),
            Gap.s,
            SbDropdown<String>(
              label: 'Status',
              value: _status,
              items: _statuses,
              onChanged: (v) => setState(() => _status = v ?? 'open'),
              icon: Icons.flag_outlined,
            ),
            Gap.s,
            DateField(
              label: 'Due by (optional)',
              value: _due,
              clearable: true,
              onChanged: (v) => setState(() => _due = v),
            ),
            Gap.s,
            SbField(
              controller: _assignee,
              label: 'Who is on it (optional)',
              icon: Icons.person_outline_rounded,
              capitalization: TextCapitalization.words,
            ),
            Gap.m,
            FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Add' : 'Save')),
          ],
        ),
      );
}
