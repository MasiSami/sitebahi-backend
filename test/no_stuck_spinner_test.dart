/// The rule that stops the same bug arriving a third time.
///
/// THE BUG, TWICE
/// A screen sets a busy flag, disables its button, awaits something, and clears
/// the flag afterwards. If the await throws, the line that clears the flag is
/// never reached: the spinner turns for ever, the button stays dead, and there is
/// no error anywhere on screen. Nothing crashes and nothing is logged, so it
/// reads to the person holding the phone as "the app is broken" with no further
/// detail available to them or to anyone helping them.
///
/// It was reported first as a sign-in that span for ever on an account that had
/// in fact signed in — closing the app and opening it again went straight to the
/// home screen. Auditing for the same shape afterwards found it in fourteen more
/// places, including the app-lock keypad (a hang there is a total lockout), the
/// onboarding screen a brand-new account lands on, the restore that had just
/// replaced the entire database, and three payment paths where the money had
/// already moved.
///
/// WHY A SOURCE SCAN AND NOT A WIDGET TEST
/// Each of those fifteen would need its own widget test with its own repo made to
/// fail, and sqflite's futures never complete inside a `flutter test` widget test
/// (see the note in helpers.dart), so most of them cannot be driven at all. The
/// defect is not really about behaviour anyway — it is about a missing `catch`,
/// which is visible in the text of the file. One scan covers every screen written
/// from here on, including screens nobody has thought of yet.
///
/// WHAT IT ASKS
/// If a method raises a busy flag and awaits anything, it must also contain a
/// `catch` or a `finally`. That is all. It does not check that the flag is
/// actually cleared there — that would need real analysis — but a method with no
/// handler at all cannot possibly clear it, and that is the case that shipped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The flags whose whole purpose is to disable a control or show a spinner while
/// work is in flight. Matched by shape rather than by a list of exact names, so a
/// screen that invents `_uploading` or `_checkingNow` is covered on the day it is
/// written instead of on the day somebody remembers to add it here. The first
/// version of this list was four literal strings and missed `_loading` because it
/// had spelled the name with a capital L.
final _flagRaised =
    RegExp(r'\b\w*(busy|saving|sending|loading|working|checking)\s*=\s*true\b',
        caseSensitive: false);

/// Where a method begins: exactly two spaces of indent — a direct member of a
/// class — then a letter, `_` or `@`, ending in the brace that opens the body.
/// Deliberately does not match `    setState(() {`, which is indented further and
/// is the thing that raises the flag rather than the method that owns it.
final _methodStart = RegExp(r'^  [A-Za-z_@].*\{\s*$');

/// `bool _busy = true;` as a field — the flag's starting value, not a method
/// raising it. Screens that begin their life loading do this on purpose.
final _fieldInit = RegExp(r'^\s*(bool|var|final\s+bool)\s+\w+\s*=\s*true\s*;');

/// Dart allows a handler with no `catch` at all — `} on Object {` — and the
/// camera sheet uses exactly that. Looking only for the word `catch` would call
/// a properly guarded method bare.
final _onlyOn = RegExp(r'\}\s*on\s+\w');

class _Site {
  final String file;
  final int line;
  final String method;
  final bool awaits;
  final bool handles;

  const _Site(this.file, this.line, this.method, this.awaits, this.handles);
}

List<_Site> _scan() {
  final out = <_Site>[];
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final src = f.readAsLinesSync();
    for (var i = 0; i < src.length; i++) {
      if (!_flagRaised.hasMatch(src[i])) continue;
      if (_fieldInit.hasMatch(src[i])) continue;

      // Walk back to the method that owns this line.
      var start = i;
      while (start > 0 && !_methodStart.hasMatch(src[start])) {
        start--;
      }
      if (start == 0) continue;

      // Brace-match forward to the end of it.
      var depth = 0;
      var end = start;
      for (var j = start; j < src.length; j++) {
        depth += '{'.allMatches(src[j]).length - '}'.allMatches(src[j]).length;
        if (depth <= 0) {
          end = j;
          break;
        }
      }
      final body = src.sublist(start, end + 1).join('\n');
      out.add(_Site(
        f.path.replaceAll(r'\', '/'),
        i + 1,
        src[start].trim(),
        body.contains('await '),
        body.contains('catch') || body.contains('finally') || _onlyOn.hasMatch(body),
      ));
    }
  }
  return out;
}

void main() {
  group('no screen can be left spinning by a throw', () {
    final sites = _scan();

    // If this ever finds nothing, the scan has broken — a rename of a flag, or a
    // change in how methods are indented — and every assertion below would pass
    // vacuously while checking nothing at all.
    test('the scan actually finds the busy flags', () {
      expect(sites, isNotEmpty);
      expect(sites.where((s) => s.awaits).length, greaterThan(8),
          reason: 'most busy flags guard an await; finding almost none means the '
              'scan stopped working rather than that the code got simpler');
    });

    test('every busy flag raised before an await has a handler', () {
      final bare = sites.where((s) => s.awaits && !s.handles).toList();
      expect(
        bare,
        isEmpty,
        reason: 'These raise a busy flag and await something with no catch or '
            'finally anywhere in the method. If the await throws, the flag is '
            'never lowered and the screen hangs with no error on it:\n'
            '${bare.map((s) => '  ${s.file}:${s.line}  in  ${s.method}').join('\n')}',
      );
    });
  });

  // The one in AppState, checked separately because it is not a screen flag and
  // the scan above would not reach it the same way. `sitesLoading` left true is a
  // spinner with no end on the app's main screen.
  test('refreshSites lowers its flag in a finally', () {
    final src = File('lib/app/state.dart').readAsStringSync();
    final i = src.indexOf('Future<void> refreshSites(');
    expect(i, greaterThan(0), reason: 'refreshSites was renamed — update this test');
    final body = src.substring(i, i + 1400);
    expect(body, contains('finally'));
    expect(body.indexOf('finally'), lessThan(body.indexOf('sitesLoading = false')),
        reason: 'the flag must be lowered inside the finally, not before it');
  });
}
