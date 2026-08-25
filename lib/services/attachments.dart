/// Photos and documents: getting them off the camera or the disk and into the
/// app's own store.
///
/// A picked file is *copied* into the app's support directory before its path is
/// recorded. The originals live in a camera cache or a downloads folder that the
/// OS is free to clear, and a site photo that vanishes a week later is worse than
/// no photo at all. Once copied, the row in `documents` and the file on disk
/// travel together — and both are inside the folder the backup already covers.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../core/config.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../data/master_repo.dart';

/// What an attachment is filed as. Free text in the database, a fixed list here
/// so the filter chips and the reports agree.
class DocType {
  const DocType._();

  static const photo = 'photo';
  static const bill = 'bill';
  static const drawing = 'drawing';
  static const contract = 'contract';
  static const other = 'other';

  static const all = [photo, bill, drawing, contract, other];

  static String label(String t) => switch (t) {
        photo => 'Site photo',
        bill => 'Bill / receipt',
        drawing => 'Drawing',
        contract => 'Contract',
        _ => 'Other',
      };
}

class Attachments {
  const Attachments._();

  static const _repo = DocumentRepo();
  static final _picker = ImagePicker();

  /// The camera is only offered where there is one.
  static bool get cameraAvailable => Platform.isAndroid || Platform.isIOS;

  /// Extensions worth offering in the file dialog. Anything else can still be
  /// chosen through "All files" — this list only sets the default filter.
  static const _docExtensions = [
    'pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic',
    'doc', 'docx', 'xls', 'xlsx', 'csv', 'txt', 'dwg', 'dxf',
  ];

  /// One photo from the camera or the gallery.
  static Future<DocumentFile?> takePhoto({
    required String siteId,
    String? siteDayId,
    bool fromCamera = false,
    String type = DocType.photo,
    String title = '',
    String? tag,
  }) async {
    final shot = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      // Site photos are for a record, not a print. Capping the long edge keeps
      // a year of daily photos to a sane size and the grid scrolling smoothly.
      maxWidth: AppConfig.maxPhotoDimension.toDouble(),
      maxHeight: AppConfig.maxPhotoDimension.toDouble(),
      imageQuality: AppConfig.photoQuality,
    );
    if (shot == null) return null;
    return _store(File(shot.path), siteId: siteId, siteDayId: siteDayId, type: type, title: title, tag: tag);
  }

  /// Several photos at once — the usual case at the end of a day.
  static Future<List<DocumentFile>> pickPhotos({
    required String siteId,
    String? siteDayId,
    String type = DocType.photo,
    String? tag,
  }) async {
    final shots = await _picker.pickMultiImage(
      maxWidth: AppConfig.maxPhotoDimension.toDouble(),
      maxHeight: AppConfig.maxPhotoDimension.toDouble(),
      imageQuality: AppConfig.photoQuality,
    );
    final out = <DocumentFile>[];
    for (final s in shots) {
      final saved = await _store(File(s.path), siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);
      if (saved != null) out.add(saved);
    }
    return out;
  }

  /// Any file at all — a PDF bill, a drawing, a spreadsheet.
  static Future<List<DocumentFile>> pickFiles({
    required String siteId,
    String? siteDayId,
    String type = DocType.bill,
    String? tag,
  }) async {
    final picked = await openFiles(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Documents & images', extensions: _docExtensions),
        const XTypeGroup(label: 'All files'),
      ],
    );
    final out = <DocumentFile>[];
    for (final f in picked) {
      final saved = await _store(File(f.path), siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);
      if (saved != null) out.add(saved);
    }
    return out;
  }

  /// Copies [src] into the app's store and records it.
  static Future<DocumentFile?> _store(
    File src, {
    required String siteId,
    String? siteDayId,
    required String type,
    String title = '',
    String? tag,
  }) async {
    if (!src.existsSync()) return null;
    final root = await AppDb.instance.filesDir('docs');
    final dir = Directory(p.join(root.path, siteId));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final id = newId();
    final ext = p.extension(src.path).toLowerCase();
    final dest = File(p.join(dir.path, '$id${ext.isEmpty ? '.bin' : ext}'));
    await src.copy(dest.path);

    return _repo.add(DocumentFile(
      id: id,
      siteId: siteId,
      siteDayId: siteDayId,
      title: title.trim().isEmpty ? p.basenameWithoutExtension(src.path) : title.trim(),
      type: type,
      filePath: dest.path,
      sizeBytes: await dest.length(),
      tag: tag,
      createdAt: nowMs(),
    ));
  }

  /// Removes the row and the file. Called from the document screen's delete —
  /// an attachment has no history worth keeping in a recycle bin, and leaving
  /// orphan bytes on a phone is unkind.
  static Future<void> remove(DocumentFile f) async {
    await _repo.purge(f.id);
    final file = File(f.filePath);
    if (file.existsSync()) {
      try {
        await file.delete();
      } on Object {
        // The row is gone either way; a locked file is not worth an error.
      }
    }
  }

  /// Bytes on disk for a site's attachments — shown on the screen so a user can
  /// see what is filling their phone.
  static Future<int> usedBytes(String siteId) async {
    final root = await AppDb.instance.filesDir('docs');
    final dir = Directory(p.join(root.path, siteId));
    if (!dir.existsSync()) return 0;
    var total = 0;
    await for (final e in dir.list(followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  static String size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(bytes < 10 * 1024 * 1024 ? 1 : 0)} MB';
  }

  static bool looksLikeImage(String path) {
    const exts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic'};
    return exts.contains(p.extension(path).toLowerCase());
  }
}
