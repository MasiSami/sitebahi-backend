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

  /// Where the phone's own camera app can be handed the job. It focuses better
  /// than any preview of ours and asks for its own permission, so on a phone this
  /// is always the route taken. A PC has no such app; there the in-app camera in
  /// `lib/ui/camera_sheet.dart` drives the webcam instead.
  static bool get systemCamera => Platform.isAndroid || Platform.isIOS;

  /// Extensions worth offering in the file dialog. Anything else can still be
  /// chosen through "All files" — this list only sets the default filter.
  static const _docExtensions = [
    'pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic',
    'doc', 'docx', 'xls', 'xlsx', 'csv', 'txt', 'dwg', 'dxf',
  ];

  static const _imageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'heic', 'bmp', 'gif'];

  /// Each dialog filter is spelled out three ways because each platform reads a
  /// different one: Windows the extensions, Android the MIME types, iOS the
  /// uniform type identifiers. Leaving a platform's field out makes its dialog
  /// silently show everything.
  static const _imageGroup = XTypeGroup(
    label: 'Images',
    extensions: _imageExtensions,
    mimeTypes: ['image/*'],
    uniformTypeIdentifiers: ['public.image'],
  );

  static const _docGroup = XTypeGroup(
    label: 'Documents & images',
    extensions: _docExtensions,
    mimeTypes: ['image/*', 'application/pdf', 'text/*'],
    uniformTypeIdentifiers: ['public.image', 'public.content'],
  );

  /// Pictures on a PC, so "choose a photo" opens where photos actually are
  /// instead of wherever the last file dialog happened to be. Null everywhere
  /// else, which the file dialogs read as "your usual place".
  static Future<String?> _picturesDir() async {
    if (!Platform.isWindows) return null;
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return null;
    final dir = Directory(p.join(home, 'Pictures'));
    return dir.existsSync() ? dir.path : null;
  }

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
  ///
  /// On a phone this is the OS photo gallery. A PC has no gallery, so there it is
  /// an image dialog that opens in Pictures; [pickImageFiles] is the same dialog
  /// without a starting folder, which is the honest difference between "gallery"
  /// and "this device" on a desktop.
  static Future<List<DocumentFile>> pickPhotos({
    required String siteId,
    String? siteDayId,
    String type = DocType.photo,
    String? tag,
  }) async {
    if (!systemCamera) {
      return pickImageFiles(
        siteId: siteId,
        siteDayId: siteDayId,
        type: type,
        tag: tag,
        startInPictures: true,
      );
    }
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

  /// Image files from anywhere on the device — a folder, a pen drive, a WhatsApp
  /// download. The gallery route above cannot reach those on a phone, which is
  /// why this exists there too and not only on a PC.
  ///
  /// These are copied at their original size: unlike the camera and gallery
  /// routes there is no resizing step here, so a 5 MB photo is stored as 5 MB.
  /// That is the trade for keeping the file exactly as the user chose it.
  static Future<List<DocumentFile>> pickImageFiles({
    required String siteId,
    String? siteDayId,
    String type = DocType.photo,
    String? tag,
    bool startInPictures = false,
  }) async {
    final picked = await openFiles(
      acceptedTypeGroups: const [_imageGroup, XTypeGroup(label: 'All files')],
      initialDirectory: startInPictures ? await _picturesDir() : null,
    );
    final out = <DocumentFile>[];
    for (final f in picked) {
      final saved = await _store(File(f.path), siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);
      if (saved != null) out.add(saved);
    }
    return out;
  }

  /// Files a photo the in-app camera just took. The capture lives in a temp
  /// folder, so it is moved into the store and the temp copy dropped.
  static Future<DocumentFile?> saveCapture(
    String path, {
    required String siteId,
    String? siteDayId,
    String type = DocType.photo,
    String title = '',
    String? tag,
  }) async {
    final src = File(path);
    final saved = await _store(src, siteId: siteId, siteDayId: siteDayId, type: type, title: title, tag: tag);
    try {
      if (src.existsSync()) await src.delete();
    } on Object {
      // The photo is safely copied; a leftover temp file is the OS's problem.
    }
    return saved;
  }

  /// Any file at all — a PDF bill, a drawing, a spreadsheet.
  static Future<List<DocumentFile>> pickFiles({
    required String siteId,
    String? siteDayId,
    String type = DocType.bill,
    String? tag,
  }) async {
    final picked = await openFiles(
      acceptedTypeGroups: const [_docGroup, XTypeGroup(label: 'All files')],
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
