/// Backup & restore.
///
/// A backup is a single SQLite file produced with `VACUUM INTO`, not a copy of
/// the live file. That matters: the database runs in WAL mode, so copying
/// `sitebahi.db` on its own can miss everything sitting in `sitebahi.db-wal`.
/// `VACUUM INTO` asks SQLite itself for a consistent, checkpointed snapshot.
///
/// Restore is deliberately blunt — close the database, swap the file, reopen —
/// because a half-merged ledger is worse than a replaced one. The caller is
/// expected to confirm first and to re-run [AppState.boot] afterwards.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../core/db.dart';
import '../core/errors.dart';

class BackupResult {
  final bool ok;
  final String message;
  final File? file;
  const BackupResult(this.ok, this.message, [this.file]);
}

class Backup {
  const Backup._();

  static String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}';
  }

  /// Writes a snapshot into the app's own `backups` folder and returns it.
  static Future<BackupResult> create() async {
    try {
      final dir = await AppDb.instance.filesDir('backups');
      final out = File(p.join(dir.path, 'sitebahi-${_stamp()}.db'));
      if (out.existsSync()) out.deleteSync();
      // Parameter binding is not allowed in VACUUM INTO, so the path is quoted
      // by doubling any single quote — the only escaping SQLite needs here.
      final safe = out.path.replaceAll("'", "''");
      await AppDb.instance.db.execute("VACUUM INTO '$safe'");
      final size = out.existsSync() ? out.lengthSync() : 0;
      if (size == 0) return const BackupResult(false, 'The backup came out empty. Nothing was written.');
      return BackupResult(true, '${_kb(size)} saved to ${out.path}', out);
    } on Object catch (e) {
      return BackupResult(false, friendlyError(e, 'Backup failed'));
    }
  }

  /// Hands the snapshot to the OS share sheet (phones) so it can go to Drive,
  /// WhatsApp or a mail draft. On desktop this falls back to a save dialog.
  static Future<BackupResult> createAndSend() async {
    final made = await create();
    if (!made.ok || made.file == null) return made;
    final file = made.file!;

    if (Platform.isAndroid || Platform.isIOS) {
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'SITEBAHI backup',
        text: 'SITEBAHI backup — keep this file safe. Restore it from Settings ▸ Backup.',
      );
      return BackupResult(true, 'Backup shared.', file);
    }

    try {
      final where = await getSaveLocation(suggestedName: p.basename(file.path));
      if (where == null) return BackupResult(true, 'Backup kept at ${file.path}', file);
      await file.copy(where.path);
      return BackupResult(true, 'Backup saved to ${where.path}', file);
    } on Object catch (e) {
      return BackupResult(
          true, friendlyError(e, 'Backup is at ${file.path}, but no save dialog opened'), file);
    }
  }

  /// The folder that holds `backups/`, `exports/` and site photos — worth
  /// showing on Windows, where the user can open it in Explorer.
  static Future<String> folder() async => (await AppDb.instance.filesDir('backups')).parent.path;

  static Future<List<File>> list() async {
    final dir = await AppDb.instance.filesDir('backups');
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.db'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  /// Lets the user pick a `.db` file. Returns null when the platform has no
  /// file picker or the user cancelled.
  static Future<File?> pick() async {
    try {
      final x = await openFile(
        acceptedTypeGroups: const [XTypeGroup(label: 'SITEBAHI backup', extensions: ['db'])],
      );
      return x == null ? null : File(x.path);
    } on Object {
      return null;
    }
  }

  /// Replaces the live database with [source]. The database is closed first and
  /// reopened after, so the caller must refresh app state (`AppState.boot`).
  static Future<BackupResult> restore(File source) async {
    if (!source.existsSync()) return const BackupResult(false, 'That file no longer exists.');
    // Declared out here so a failure can tell the user where their old data went.
    // Everything below this line runs after the live database has been deleted,
    // so "restore failed" without naming the rollback file would read as "your
    // data is gone" — which is the one thing it must never say by accident.
    File? rollback;
    try {
      final live = AppDb.instance.db.path;

      // Prove it is a SQLite file before destroying the current one.
      final head = await source.openRead(0, 16).first;
      final magic = String.fromCharCodes(head.take(15));
      if (!magic.startsWith('SQLite format 3')) {
        return const BackupResult(false, 'That is not a SITEBAHI backup file.');
      }

      // Keep the outgoing database so a bad restore is not the end of the story.
      final dir = await AppDb.instance.filesDir('backups');
      rollback = File(p.join(dir.path, 'before-restore-${_stamp()}.db'));
      final safe = rollback.path.replaceAll("'", "''");
      await AppDb.instance.db.execute("VACUUM INTO '$safe'");

      await AppDb.instance.close();
      for (final suffix in const ['', '-wal', '-shm']) {
        final f = File('$live$suffix');
        if (f.existsSync()) f.deleteSync();
      }
      await source.copy(live);
      await AppDb.instance.open();

      return BackupResult(true, 'Restored. The previous data is kept at ${rollback.path}', rollback);
    } on Object catch (e) {
      // Make sure the app is never left with no database at all.
      if (!AppDb.instance.isOpen) {
        try {
          await AppDb.instance.open();
        } on Object {/* reported below */}
      }
      final saved = rollback != null && rollback.existsSync()
          ? ' Your data before this attempt is at ${rollback.path} — restore that file.'
          : '';
      return BackupResult(false, '${friendlyError(e, 'Restore failed')}$saved', rollback);
    }
  }

  static String _kb(int bytes) =>
      bytes < 1024 * 1024 ? '${(bytes / 1024).round()} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  static String size(File f) => f.existsSync() ? _kb(f.lengthSync()) : '—';
}
