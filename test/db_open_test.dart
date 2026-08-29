/// Regression guard for the bug that made every Android build unusable.
///
/// `AppDb.open()` used to send `PRAGMA journal_mode = WAL` through
/// `Database.execute()`. On Android sqflite routes that to
/// `SQLiteDatabase.execSQL()`, which refuses any statement that answers with a
/// result set:
///
///   DatabaseException(unknown error (code 0 SQLITE_OK): Queries can be
///   performed using SQLiteDatabase query or rawQuery methods only.)
///   sql 'PRAGMA journal_mode = WAL' args [] during open, closing...
///
/// `journal_mode` reports back the mode it settled on, so it is exactly such a
/// statement. The throw aborted `openDatabase()`, `AppState.boot()` caught it
/// and every install stopped on "Could not open your data". Desktop never saw
/// it because `sqflite_common_ffi` has no such restriction, which is why the
/// bug survived so long.
///
/// The tests below hold both halves of the fix in place: row-returning pragmas
/// go through `rawQuery`, and a pragma that a platform rejects anyway costs the
/// user speed rather than the whole app.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/db.dart';

import 'helpers.dart';

/// Pragmas whose *setter* form still answers with a row. Every pragma read
/// (`PRAGMA foo`, no `=`) returns rows, so only the assignments need listing.
const _rowReturningSetters = <String>['journal_mode', 'locking_mode'];

/// Whether Android's `execSQL()` would reject [sql].
///
/// Deliberately conservative: a bare `PRAGMA` read is treated as row-returning
/// even for the handful that answer with nothing, because routing one of those
/// through `rawQuery` is harmless while the reverse mistake bricks the app.
bool _returnsRows(String sql) {
  final s = sql.toLowerCase();
  if (!s.contains('pragma')) return false;
  if (!s.contains('=')) return true;
  return _rowReturningSetters.any(s.contains);
}

/// Every `'...'` literal on [line], so a scan can look at what a call is
/// actually handed rather than at the call itself.
Iterable<String> _literals(String line) =>
    RegExp("'([^'\n]*)'").allMatches(line).map((m) => m.group(1)!);

void main() {
  group('database opens', () {
    useInMemoryDb();

    test('at the current schema version', () async {
      final rows = await AppDb.instance.db.rawQuery('PRAGMA user_version');
      expect(rows.first.values.first, kDbVersion);
    });

    test('with a journal mode the connection reports back', () async {
      // The read that used to be a write: proof the pragma is reachable through
      // rawQuery, which is the path the fix put it on.
      final rows = await AppDb.instance.db.rawQuery('PRAGMA journal_mode');
      expect(rows, isNotEmpty);
      expect(rows.first.values.first, isNotNull);
    });
  });

  group('source rules', () {
    late final List<File> sources;
    late final String dbSource;

    setUpAll(() {
      sources = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(sources, isNotEmpty, reason: 'run tests from the project root');
      dbSource = File('lib/core/db.dart').readAsStringSync();
    });

    test('no execute() is handed a row-returning statement', () {
      final offenders = <String>[];
      for (final file in sources) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!line.contains('.execute(')) continue;
          for (final sql in _literals(line)) {
            if (_returnsRows(sql)) {
              offenders.add('${file.path}:${i + 1}  $sql');
            }
          }
        }
      }
      expect(offenders, isEmpty,
          reason: 'Android rejects these through execute(); use rawQuery():\n'
              '${offenders.join('\n')}');
    });

    test('no execute() is handed more than one statement', () {
      // execSQL() takes a single statement too, so a `;`-joined pair fails on
      // Android for the same reason and passes everywhere else.
      final offenders = <String>[];
      for (final file in sources) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!lines[i].contains('.execute(')) continue;
          for (final sql in _literals(lines[i])) {
            final trimmed = sql.trim();
            final semi = trimmed.indexOf(';');
            if (semi != -1 && semi != trimmed.length - 1) {
              offenders.add('${file.path}:${i + 1}  $sql');
            }
          }
        }
      }
      expect(offenders, isEmpty,
          reason: 'split these into one execute() per statement:\n'
              '${offenders.join('\n')}');
    });

    test('every onOpen pragma is tuned, not executed', () {
      // The pragmas in onOpen are performance hints. Routing them through
      // _tune() is what keeps a platform that rejects one from taking the whole
      // app down with it.
      final onOpen = RegExp(r'onOpen: \(d\) async \{(.*?)\n        \},',
              dotAll: true)
          .firstMatch(dbSource);
      expect(onOpen, isNotNull, reason: 'onOpen block moved or changed shape');

      final body = onOpen!.group(1)!;
      for (final line in body.split('\n')) {
        if (!line.contains('PRAGMA') || line.trimLeft().startsWith('//')) {
          continue;
        }
        expect(line, contains('_tune('),
            reason: 'a bare pragma call in onOpen can abort open()');
        if (_returnsRows(_literals(line).first)) {
          expect(line, contains('returnsRows: true'),
              reason: 'this pragma answers with a row, so it needs rawQuery');
        }
      }
    });

    test('_tune swallows what a platform will not accept', () {
      final tune = RegExp(r'Future<void> _tune\(.*?\n  \}', dotAll: true)
          .firstMatch(dbSource);
      expect(tune, isNotNull, reason: '_tune moved or changed shape');
      expect(tune!.group(0), contains('catch'));
      expect(tune.group(0), contains('rawQuery'));
    });
  });
}
