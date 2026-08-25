/// Photos and papers for one site.
///
/// A site's record is not only figures. The photo of the slab before the pour,
/// the vendor's bill, the signed contract — when a claim is disputed six months
/// later, this is what settles it. So attachments live beside the money rather
/// than in someone's gallery.
///
/// Files are copied into the app's own folder when they are added (see
/// [Attachments]), which means they are inside the backup and they survive the
/// phone clearing its camera cache.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../services/attachments.dart';
import '../../services/exporter.dart';
import '../../ui/widgets.dart';

class DocumentsPage extends StatefulWidget {
  final String siteId;

  /// When set, the screen is the attachment list of one day and everything
  /// added here is filed against that day.
  final String? dayId;

  const DocumentsPage({super.key, required this.siteId, this.dayId});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  static const _repo = DocumentRepo();

  List<DocumentFile> _files = const [];
  String _type = 'all';
  int _usedBytes = 0;
  bool _loading = true;
  bool _busy = false;

  bool get _dayScoped => widget.dayId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await _repo.list(siteId: widget.siteId, siteDayId: widget.dayId, type: _type);
    final used = await Attachments.usedBytes(widget.siteId);
    if (!mounted) return;
    setState(() {
      _files = files;
      _usedBytes = used;
      _loading = false;
    });
  }

  // ---- adding -------------------------------------------------------------

  Future<void> _add() async {
    final choice = await showActionSheet<String>(
      context,
      title: 'Add an attachment',
      actions: [
        if (Attachments.cameraAvailable)
          const SheetAction(
            icon: Icons.photo_camera_outlined,
            label: 'Take a photo',
            note: 'Straight from the camera',
            value: 'camera',
          ),
        const SheetAction(
          icon: Icons.photo_library_outlined,
          label: 'Pick photos',
          note: 'One or several from the gallery',
          value: 'gallery',
        ),
        const SheetAction(
          icon: Icons.attach_file_rounded,
          label: 'Pick a file',
          note: 'A bill, a drawing, a PDF',
          value: 'file',
        ),
      ],
    );
    if (choice == null || !mounted) return;

    // A file is filed as something before it is picked, so the type is known at
    // the moment the row is written and no row ever has to be rewritten.
    var type = DocType.photo;
    if (choice == 'file') {
      final picked = await _askType();
      if (picked == null || !mounted) return;
      type = picked;
    }

    setState(() => _busy = true);
    try {
      final added = <DocumentFile>[];
      switch (choice) {
        case 'camera':
          final one = await Attachments.takePhoto(
              siteId: widget.siteId, siteDayId: widget.dayId, fromCamera: true, type: type);
          if (one != null) added.add(one);
        case 'gallery':
          added.addAll(await Attachments.pickPhotos(siteId: widget.siteId, siteDayId: widget.dayId, type: type));
        default:
          added.addAll(await Attachments.pickFiles(siteId: widget.siteId, siteDayId: widget.dayId, type: type));
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (added.isEmpty) return;
      await _load();
      if (mounted) {
        showSnack(context, added.length == 1 ? '1 attachment added.' : '${added.length} attachments added.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Could not add that. $e', error: true);
    }
  }

  Future<String?> _askType() => showActionSheet<String>(
        context,
        title: 'File it as',
        actions: [
          for (final t in DocType.all)
            SheetAction(
              icon: _iconOf(t),
              label: DocType.label(t),
              value: t,
            ),
        ],
      );

  // ---- one attachment -----------------------------------------------------

  Future<void> _menu(DocumentFile f) async {
    final exists = File(f.filePath).existsSync();
    final choice = await showActionSheet<String>(
      context,
      title: f.title.isEmpty ? DocType.label(f.type) : f.title,
      actions: [
        if (exists && Attachments.looksLikeImage(f.filePath))
          const SheetAction(icon: Icons.zoom_out_map_rounded, label: 'View full screen', value: 'view'),
        if (exists) const SheetAction(icon: Icons.ios_share_rounded, label: 'Share or save a copy', value: 'share'),
        const SheetAction(icon: Icons.drive_file_rename_outline_rounded, label: 'Rename', value: 'rename'),
        const SheetAction(icon: Icons.sell_outlined, label: 'Change what it is filed as', value: 'type'),
        const SheetAction(icon: Icons.delete_outline_rounded, label: 'Delete', value: 'delete', destructive: true),
      ],
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'view':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _Viewer(file: f)));
      case 'share':
        final r = await Exporter.send(File(f.filePath), subject: f.title);
        if (mounted) showSnack(context, r.message, error: !r.ok);
      case 'rename':
        final name = await showFormSheet<String>(
          context,
          title: 'Rename',
          builder: (_) => _NameForm(initial: f.title),
        );
        if (name == null) return;
        await _replace(f, title: name);
      case 'type':
        final t = await _askType();
        if (t == null) return;
        await _replace(f, type: t);
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Delete this attachment?',
          message: '${f.title.isEmpty ? DocType.label(f.type) : f.title} will be removed from the site and '
              'the file deleted from this device. This cannot be undone.',
          yes: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        await Attachments.remove(f);
        await _load();
        if (mounted) showSnack(context, 'Attachment deleted.');
    }
  }

  /// `documents` rows are written once and never updated, so a rename is a purge
  /// and a re-add of the same id — the file on disk is untouched.
  Future<void> _replace(DocumentFile f, {String? title, String? type}) async {
    await _repo.purge(f.id);
    await _repo.add(DocumentFile(
      id: f.id,
      siteId: f.siteId,
      siteDayId: f.siteDayId,
      title: title ?? f.title,
      type: type ?? f.type,
      filePath: f.filePath,
      sizeBytes: f.sizeBytes,
      tag: f.tag,
      createdAt: f.createdAt,
    ));
    await _load();
  }

  // ---- build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final site = app.siteById(widget.siteId);
    final th = Theme.of(context);
    final images = _files.where((f) => Attachments.looksLikeImage(f.filePath)).toList();
    final papers = _files.where((f) => !Attachments.looksLikeImage(f.filePath)).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_dayScoped ? 'Day attachments' : 'Photos & documents'),
            if (site != null)
              Text(site.name, style: th.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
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
                        StatTile(label: 'Attachments', value: '${_files.length}', valueSize: 16),
                        StatTile(label: 'Photos', value: '${images.length}', valueSize: 16),
                        StatTile(label: 'Files', value: '${papers.length}', valueSize: 16),
                        StatTile(
                          label: 'On this device',
                          value: Attachments.size(_usedBytes),
                          valueSize: 16,
                          sub: _dayScoped ? 'whole site' : null,
                        ),
                      ],
                    ),
                  ),
                  Gap.m,
                  ChipRow<String>(
                    value: _type,
                    options: [
                      ('all', 'Everything'),
                      for (final t in DocType.all) (t, DocType.label(t)),
                    ],
                    onChanged: (v) {
                      setState(() => _type = v);
                      _load();
                    },
                  ),
                  Gap.m,
                  if (_loading)
                    const LoadingState()
                  else if (_files.isEmpty)
                    EmptyState(
                      compact: true,
                      icon: Icons.add_a_photo_outlined,
                      title: _type == 'all' ? 'Nothing attached yet' : 'Nothing filed as ${DocType.label(_type)}',
                      message: _type == 'all'
                          ? 'Photos of the work, vendor bills, drawings, the contract — anything worth '
                              'proving later. Files are copied into the app, so clearing your gallery '
                              'will not lose them.'
                          : 'Change the filter, or add one.',
                      actionLabel: 'Add an attachment',
                      onAction: _busy ? null : _add,
                    )
                  else ...[
                    if (images.isNotEmpty) ...[
                      SectionTitle(
                        'Photos',
                        subtitle: '${images.length} image${images.length == 1 ? '' : 's'} • tap to open',
                        icon: Icons.image_outlined,
                        padding: const EdgeInsets.only(bottom: 8),
                      ),
                      AutoGrid(
                        minTileWidth: 108,
                        spacing: 8,
                        children: [
                          for (final f in images) _Thumb(file: f, onTap: () => _menu(f)),
                        ],
                      ),
                      Gap.l,
                    ],
                    if (papers.isNotEmpty) ...[
                      SectionTitle(
                        'Files',
                        subtitle: '${papers.length} document${papers.length == 1 ? '' : 's'}',
                        icon: Icons.description_outlined,
                        padding: const EdgeInsets.only(bottom: 8),
                      ),
                      for (final f in papers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _PaperRow(file: f, onTap: () => _menu(f)),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add_rounded),
        label: Text(_busy ? 'Adding…' : 'Attach'),
      ),
    );
  }
}

IconData _iconOf(String type) => switch (type) {
      DocType.photo => Icons.image_outlined,
      DocType.bill => Icons.receipt_long_outlined,
      DocType.drawing => Icons.architecture_rounded,
      DocType.contract => Icons.handshake_outlined,
      _ => Icons.insert_drive_file_outlined,
    };

// ---------------------------------------------------------------------------
// tiles
// ---------------------------------------------------------------------------

class _Thumb extends StatelessWidget {
  final DocumentFile file;
  final VoidCallback onTap;
  const _Thumb({required this.file, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final f = File(file.filePath);
    final gone = !f.existsSync();

    return InkWell(
      onTap: onTap,
      borderRadius: R.rCard,
      child: ClipRRect(
        borderRadius: R.rCard,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: gone
                  ? Container(
                      color: th.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const Icon(Icons.broken_image_outlined, color: AppColor.muted),
                    )
                  : Image.file(
                      f,
                      fit: BoxFit.cover,
                      // A grid of full-resolution site photos is the fastest way
                      // to make a phone stutter. Decode them at tile size.
                      cacheWidth: 320,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (_, __, ___) => Container(
                        color: th.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: const Icon(Icons.broken_image_outlined, color: AppColor.muted),
                      ),
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 5),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC000000)],
                  ),
                ),
                child: Text(
                  Fmt.date(file.createdAt),
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaperRow extends StatelessWidget {
  final DocumentFile file;
  final VoidCallback onTap;
  const _PaperRow({required this.file, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final gone = !File(file.filePath).existsSync();
    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColor.primaryTint, borderRadius: R.rInput),
            child: Icon(_iconOf(file.type), size: 18, color: AppColor.primaryDark),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.title.isEmpty ? DocType.label(file.type) : file.title,
                  style: th.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  gone
                      ? 'File missing from this device'
                      : '${DocType.label(file.type)} • ${Attachments.size(file.sizeBytes)} • ${Fmt.date(file.createdAt)}',
                  style: th.textTheme.bodySmall?.copyWith(color: gone ? AppColor.danger : null),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const Icon(Icons.more_vert_rounded, size: 18, color: AppColor.faint),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// full screen image
// ---------------------------------------------------------------------------

class _Viewer extends StatelessWidget {
  final DocumentFile file;
  const _Viewer({required this.file});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(
            file.title.isEmpty ? DocType.label(file.type) : file.title,
            style: const TextStyle(fontSize: 15),
          ),
          actions: [
            IconButton(
              tooltip: 'Share or save a copy',
              onPressed: () => Exporter.send(File(file.filePath), subject: file.title),
              icon: const Icon(Icons.ios_share_rounded),
            ),
          ],
        ),
        // Pinch to zoom on a phone, scroll-wheel zoom with a mouse.
        body: InteractiveViewer(
          minScale: 1,
          maxScale: 6,
          child: Center(child: Image.file(File(file.filePath))),
        ),
      );
}

// ---------------------------------------------------------------------------
// rename
// ---------------------------------------------------------------------------

class _NameForm extends StatefulWidget {
  final String initial;
  const _NameForm({required this.initial});

  @override
  State<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends State<_NameForm> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    if (v.isEmpty) {
      showSnack(context, 'Give it a name so it can be found later.', error: true);
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: _c,
            label: 'Name',
            hint: 'Slab pour, east side',
            autofocus: true,
            action: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          Gap.l,
          Row(
            children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
              Gap.m,
              Expanded(child: FilledButton(onPressed: _submit, child: const Text('Save'))),
            ],
          ),
        ],
      );
}
