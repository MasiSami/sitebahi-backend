/// SITEBAHI — turning a caught exception into a sentence.
///
/// Every write in this app can fail for a handful of dull, real reasons: the
/// disk is full, the file is open in another copy, a unique index refused a
/// duplicate. What a site owner needs on screen is which one it was and what to
/// do about it.
///
/// What they used to get was `e.toString()`. For sqflite that is not a sentence,
/// it is the statement:
///
///     DatabaseException(UNIQUE constraint failed: day_entries.site_id,
///     day_entries.labour_id) sql 'INSERT INTO day_entries (id, site_id, ...)
///     VALUES (?, ?, ...)' args [dbf3..., site_9f..., 'Ramesh', 240000, ...]
///
/// which puts the schema and the row's own values into a snackbar — on a screen
/// that gets photographed and sent to whoever is helping. It also tells the
/// person holding the phone nothing they can act on.
///
/// So: [friendlyError] for the screen, and the raw text to the debug console
/// where a developer can still read it.
library;

import 'package:flutter/foundation.dart';

/// `'<action>. <cause>'` — safe to show anywhere.
///
/// [action] is what was being attempted, capitalised and without a full stop:
/// `'Could not save that entry'`. The cause is worked out from [error] and
/// always ends in a full stop, so the two join cleanly.
///
/// The raw error goes to [debugPrint], which is a no-op in a release build. That
/// is deliberate: in debug the detail is one line away, and in release it cannot
/// leak into a screenshot.
String friendlyError(Object error, String action, {StackTrace? stack}) {
  debugPrint('$action failed: $error');
  if (stack != null) debugPrintStack(stackTrace: stack, label: action);
  return '$action. ${errorCause(error)}';
}

/// The cause of [error] as one sentence, or a neutral fallback.
///
/// Matched on the message text rather than on exception types, for two reasons.
/// The interesting failures are SQLite's, and sqflite wraps every one of them in
/// the same `DatabaseException` — the type says nothing, only the text does.
/// SQLite's messages are also fixed English, never localised, so a substring
/// match on them is stable in a way it would not be for an OS error string.
String errorCause(Object error) {
  final s = error.toString().toLowerCase();

  // ---- the data file itself ------------------------------------------------
  // Ordered before the constraint checks: a corrupt or full database can report
  // a failure that also mentions a constraint, and the file is the bigger news.
  if (s.contains('database or disk is full') ||
      s.contains('no space left') ||
      s.contains('enospc') ||
      s.contains('disk full')) {
    return 'The disk is full. Free some space and try again — nothing was saved.';
  }
  if (s.contains('not a database') ||
      s.contains('database disk image is malformed') ||
      s.contains('file is encrypted') ||
      s.contains('disk i/o error')) {
    return 'The data file could not be read. Restore your most recent backup '
        'from Settings before entering anything else.';
  }
  if (s.contains('readonly database') || s.contains('attempt to write a readonly')) {
    return 'The data file is read-only, so nothing can be saved to it. Check '
        'that the SITEBAHI folder is not on a locked drive.';
  }
  if (s.contains('database is locked') || s.contains('database is busy')) {
    return 'The data file is busy. If SITEBAHI is open in another window, close '
        'it and try again.';
  }

  // ---- what the schema refused --------------------------------------------
  if (s.contains('unique constraint failed')) {
    return 'That would be a second copy of something already recorded. Open the '
        'existing row and edit it instead.';
  }
  if (s.contains('foreign key constraint failed')) {
    return 'Something this belongs to is no longer there. Go back, reopen the '
        'page and try again.';
  }
  if (s.contains('not null constraint failed')) {
    return 'A required field was left empty.';
  }
  if (s.contains('check constraint failed')) {
    return 'One of the values is not allowed here.';
  }
  if (s.contains('no such table') || s.contains('no such column')) {
    // Only reachable if an upgrade half-ran, which is worth naming plainly
    // rather than dressing up: the fix is a reinstall or a restore.
    return 'This copy of the app and its data file do not match. Reinstall the '
        'latest version, or restore a backup.';
  }

  // ---- files and permissions ----------------------------------------------
  if (s.contains('permission denied') ||
      s.contains('access is denied') ||
      s.contains('pathaccessexception') ||
      s.contains('operation not permitted')) {
    return 'The file could not be opened. It may already be open in another '
        'program, or in a folder this app cannot write to.';
  }
  if (s.contains('no such file') || s.contains('cannot find the file')) {
    return 'That file is not there any more. It may have been moved or deleted.';
  }
  if (s.contains('file name too long') || s.contains('filename or extension is too long')) {
    return 'The file name is too long. Try a shorter one.';
  }

  // ---- the outside world ---------------------------------------------------
  if (s.contains('socketexception') ||
      s.contains('failed host lookup') ||
      s.contains('network is unreachable') ||
      s.contains('connection refused')) {
    return 'No internet connection. Everything else in SITEBAHI works offline; '
        'this part does not.';
  }
  if (s.contains('timeoutexception') || s.contains('timed out')) {
    return 'It took too long and was stopped. Try again.';
  }
  if (s.contains('missingpluginexception')) {
    return 'That is not available in this build of the app.';
  }
  if (s.contains('formatexception')) {
    return 'One of the values could not be read. Check the numbers and dates.';
  }

  return 'Something unexpected went wrong. Try again, and if it keeps '
      'happening take a backup from Settings before carrying on.';
}
