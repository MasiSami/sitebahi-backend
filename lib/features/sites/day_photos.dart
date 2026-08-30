/// The day's photos, inline on the day screen.
///
/// This is the "first day we did this, and here is the proof" record. It sits
/// with the day's money rather than behind a separate documents screen because
/// the two are one act: a user who has just entered ₹4,000 of labour is the same
/// user who has three photos on their phone from that morning, and asking them to
/// navigate somewhere else to file them means the photos never get filed.
///
/// Photos of a day are deliberately not a paid feature. The documents *vault* —
/// contracts, drawings, the site-wide filing cabinet with types and filters —
/// stays Pro; a day's own photos are part of recording the day.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../services/attachments.dart';
import '../../ui/photo_source.dart';
import '../../ui/photo_viewer.dart';
import '../../ui/widgets.dart';

class DayPhotoStrip extends StatefulWidget {
  final String siteId;
  final String dayId;
  final int dayNumber;

  /// A locked day shows its photos but takes no new ones and deletes none.
  final bool locked;

  const DayPhotoStrip({
    super.key,
    required this.siteId,
    required this.dayId,
    required this.dayNumber,
    this.locked = false,
  });

  @override
  State<DayPhotoStrip> createState() => _DayPhotoStripState();
}

class _DayPhotoStripState extends State<DayPhotoStrip> {
  List<DocumentFile> _photos = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final list = await app.docsRepo.list(siteDayId: widget.dayId);
    if (!mounted) return;
    setState(() {
      // Images first so the strip reads as a photo strip; a bill PDF attached to
      // the same day still shows, just after the pictures.
      _photos = [
        ...list.where((f) => Attachments.looksLikeImage(f.filePath)),
        ...list.where((f) => !Attachments.looksLikeImage(f.filePath)),
      ];
      _loading = false;
    });
  }

  bool _blockedByLock() {
    if (!widget.locked) return false;
    showSnack(context, 'This day is locked. Unlock it to add or remove photos.', error: true);
    return true;
  }

  Future<void> _add(PhotoSource source) async {
    if (_blockedByLock() || _busy) return;
    setState(() => _busy = true);
    try {
      final added = await runPhotoSource(
        context,
        source,
        siteId: widget.siteId,
        siteDayId: widget.dayId,
        tag: 'day-${widget.dayNumber}',
      );
      if (!mounted) return;
      if (added.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, added.length == 1
          ? 'Photo added to day ${widget.dayNumber}.'
          : '${added.length} photos added to day ${widget.dayNumber}.');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      // A picker that was cancelled, a permission that was refused, a disk that
      // is full — the user gets a sentence, never the exception.
      showSnack(context, 'Could not add the photo. Check storage permission and free space.', error: true);
      debugPrint('day photo add failed: $e');
    }
  }

  /// Camera, gallery, or a folder — the same three choices on a phone and on a PC.
  Future<void> _addFlow() async {
    if (_blockedByLock()) return;
    final source = await askPhotoSource(context, title: 'Add a photo of day ${widget.dayNumber}');
    if (source == null || !mounted) return;
    await _add(source);
  }

  Future<void> _open(int index) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PhotoViewer(
        photos: _photos,
        initialIndex: index,
        onDelete: widget.locked
            ? null
            : (f) async {
                await Attachments.remove(f);
                await _load();
              },
      ),
    ));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final n = _photos.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Photos of this day',
          subtitle: _loading
              ? 'Loading…'
              : n == 0
                  ? 'Show what was done — the photos stay with this day'
                  : '$n photo${n == 1 ? '' : 's'} • tap to view, swipe for the next',
          icon: Icons.photo_camera_outlined,
          padding: const EdgeInsets.only(bottom: 8),
          trailing: n == 0 || widget.locked
              ? null
              : IconButton(
                  tooltip: 'Add a photo',
                  visualDensity: VisualDensity.compact,
                  onPressed: _busy ? null : _addFlow,
                  icon: const Icon(Icons.add_a_photo_outlined, size: 19),
                ),
        ),
        if (_loading)
          const SizedBox(height: 30, child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        else if (n == 0)
          SbCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            onTap: widget.locked ? null : (_busy ? null : _addFlow),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Tint.primary(context), borderRadius: R.rInput),
                  child: Icon(
                    widget.locked ? Icons.photo_outlined : Icons.add_a_photo_outlined,
                    size: 17,
                    color: Tint.onPrimary(context),
                  ),
                ),
                Gap.m,
                Expanded(
                  child: Text(
                    widget.locked
                        ? 'No photos were added to this day.'
                        : Attachments.systemCamera
                            ? 'Take a photo of today’s work, or upload from gallery or this phone'
                            : 'Upload from this PC, or take a photo if a camera is connected',
                    style: th.textTheme.bodySmall,
                    maxLines: 2,
                  ),
                ),
                if (!widget.locked) Icon(Icons.chevron_right_rounded, size: 18, color: Tint.faint(context)),
              ],
            ),
          )
        else
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: widget.locked ? n : n + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (c, i) {
                if (!widget.locked && i == n) return _AddTile(busy: _busy, onTap: _addFlow);
                return _Thumb(file: _photos[i], onTap: () => _open(i));
              },
            ),
          ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;
  const _AddTile({required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: busy ? null : onTap,
        borderRadius: R.rInput,
        child: Container(
          width: 88,
          height: 88,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: R.rInput,
            color: Tint.primary(context),
            border: Border.all(color: AppColor.primary.withValues(alpha: .3)),
          ),
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined, size: 20, color: Tint.onPrimary(context)),
                    const SizedBox(height: 3),
                    Text('Add',
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: Tint.onPrimary(context), fontWeight: FontWeight.w600)),
                  ],
                ),
        ),
      );
}

class _Thumb extends StatelessWidget {
  final DocumentFile file;
  final VoidCallback onTap;
  const _Thumb({required this.file, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final f = File(file.filePath);
    final image = Attachments.looksLikeImage(file.filePath) && f.existsSync();
    return InkWell(
      onTap: onTap,
      borderRadius: R.rInput,
      child: Container(
        width: 88,
        height: 88,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: R.rInput,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: image
            ? Image.file(
                f,
                fit: BoxFit.cover,
                // A thumbnail decoded at full camera resolution is what makes a
                // photo strip stutter; 176 px is twice the 88 px tile.
                cacheWidth: 176,
                errorBuilder: (c, e, s) => Center(
                  child: Icon(Icons.broken_image_outlined, size: 20, color: Tint.muted(context)),
                ),
              )
            : Center(
                child: Icon(
                  f.existsSync() ? Icons.description_outlined : Icons.image_not_supported_outlined,
                  size: 20,
                  color: Tint.muted(context),
                ),
              ),
      ),
    );
  }
}
