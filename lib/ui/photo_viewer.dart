/// Full-screen photo viewer with swipe between shots.
///
/// Shared by the day-wise photo strip and the documents vault so a photo opens
/// the same way wherever it was tapped. Takes the whole list rather than one
/// file: a day's photos are looked through in sequence, and having to back out
/// to the strip between each one is the difference between a record that gets
/// checked and one that does not.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../services/attachments.dart';
import '../services/exporter.dart';
import 'widgets.dart';

class PhotoViewer extends StatefulWidget {
  final List<DocumentFile> photos;
  final int initialIndex;

  /// Called after the user confirms a delete. Null hides the delete action —
  /// which is how a locked day stays locked.
  final Future<void> Function(DocumentFile)? onDelete;

  const PhotoViewer({
    super.key,
    required this.photos,
    this.initialIndex = 0,
    this.onDelete,
  });

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _pages;
  late List<DocumentFile> _list;
  late int _i;

  @override
  void initState() {
    super.initState();
    _list = [...widget.photos];
    _i = widget.initialIndex.clamp(0, _list.isEmpty ? 0 : _list.length - 1);
    _pages = PageController(initialPage: _i);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final onDelete = widget.onDelete;
    if (onDelete == null || _list.isEmpty) return;
    final f = _list[_i];
    final ok = await confirm(
      context,
      title: 'Delete this photo?',
      message: 'It is removed from this device as well. This cannot be undone.',
      yes: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    await onDelete(f);
    if (!mounted) return;
    setState(() {
      _list.removeAt(_i);
      if (_i >= _list.length) _i = _list.length - 1;
    });
    if (_list.isEmpty) {
      Navigator.pop(context);
    } else {
      _pages.jumpToPage(_i);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const Scaffold(backgroundColor: Colors.black, body: SizedBox.shrink());
    final f = _list[_i];
    final title = f.title.isEmpty ? DocType.label(f.type) : f.title;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        // Without this the photo's name is black on a black bar: the app-wide bar
        // style sets a dark title colour, and a theme title style wins over
        // `foregroundColor`.
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color: Colors.white),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              _list.length == 1
                  ? Fmt.dateTime(f.createdAt)
                  : '${_i + 1} of ${_list.length} • ${Fmt.dateTime(f.createdAt)}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Share or save a copy',
            onPressed: () => Exporter.send(File(f.filePath), subject: title),
            icon: const Icon(Icons.ios_share_rounded),
          ),
          if (widget.onDelete != null)
            IconButton(
              tooltip: 'Delete photo',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: _list.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (c, i) {
          final file = File(_list[i].filePath);
          if (!file.existsSync()) {
            return const Center(
              child: Text('This file is missing from the device.', style: TextStyle(color: Colors.white70)),
            );
          }
          // Pinch to zoom on a phone, scroll-wheel zoom with a mouse.
          return InteractiveViewer(
            minScale: 1,
            maxScale: 6,
            child: Center(child: Image.file(file)),
          );
        },
      ),
    );
  }
}
