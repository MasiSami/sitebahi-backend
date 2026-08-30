/// The owner's window into the app — the only thing SITEBAHI ever sends off a
/// user's device.
///
/// WHY THIS EXISTS
/// The ledger is deliberately offline: a site's money never leaves the phone it
/// was typed on. But the owner still has to answer two questions that no local
/// database can answer, because they are about OTHER people's devices:
///
///   "who is using the app?"        -> a sign-up, and later sign-ins
///   "who paid me, and for what?"   -> a payment claim and its activation
///
/// So this file records those events and nothing else. No site, no day entry,
/// no rupee figure out of anybody's ledger, no name, no location, no contacts.
/// A phone number — the identity the account is already made against, and the
/// number the owner has to reply to with a code — plus which plan and when.
/// That line is not squeamishness: it is what keeps both stores' privacy
/// answers to one sentence and the storage bill at zero.
///
/// WHY IT WRITES TO A QUEUE INSTEAD OF THE NETWORK
/// A mason standing in a basement has no signal, and the whole point of this
/// app is that he can still record the day. So an event is never sent inline.
/// It goes into the `outbox` table — which has sat in the schema since v1
/// waiting for exactly this — and a drain sends it when there is both a network
/// and a sink. Two consequences worth knowing:
///
///   * Events recorded BEFORE any backend exists are not lost. They wait in the
///     outbox on each device, and the first build that ships a sink flushes
///     them, carrying the original `created_at`. Nothing about today's offline
///     build has to be thrown away to get the owner's list later.
///   * A failed send can never fail the thing that caused it. Signing in must
///     not depend on a server being up, so [record] swallows everything and
///     [flush] is deliberately not awaited by its callers.
///
/// WHAT IS STILL MISSING, PLAINLY
/// [sink] is null in this build, so events queue and go nowhere. The sink needs
/// a Firebase project's `google-services.json`, and that can only be created
/// inside the owner's own Google account. `firebase/firestore.rules` in this
/// repo is the matching rule set: a signed-in user may append its own events
/// and read nothing at all; one number is the only reader.
library;

import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/db.dart';

/// The events the owner is allowed to see.
enum CloudEventKind {
  /// A brand new account was made on some device.
  signup,

  /// An account signed in again. Kept apart from [signup] so the owner can read
  /// growth and activity as two different numbers instead of one blurred one.
  login,

  /// The free 3-day trial was taken.
  trialStarted,

  /// A buyer says they have paid and typed a UTR. This is the one event that
  /// asks the owner to DO something: check the bank, then mint a code.
  paymentClaimed,

  /// Money confirmed — the owner's code was accepted, or a gateway verified it.
  paymentConfirmed,

  /// Pro turned on, whichever of the three things granted it.
  proActivated,

  /// The account and every row it owned were wiped from the device. Recorded
  /// because the owner's list would otherwise keep showing a user who is gone,
  /// and because both stores ask to be shown that deletion actually happens.
  accountDeleted,
}

/// One queued event, as it sits in the `outbox` table.
class CloudRecord {
  const CloudRecord({
    required this.id,
    required this.kind,
    required this.accountId,
    required this.data,
    required this.createdAt,
    required this.attempts,
  });

  final String id;
  final String kind;
  final String accountId;
  final Map<String, Object?> data;
  final int createdAt;
  final int attempts;

  /// Exactly what goes on the wire. `at` is the moment on the user's device and
  /// not the moment of the send: an event drained after a week offline has to
  /// sort where it belongs in the owner's list, not at the top of it.
  Map<String, Object?> toWire() => {
        'event': kind,
        'account': accountId,
        'at': createdAt,
        ...data,
      };
}

/// Where drained events go. There is no implementation in this build.
abstract class CloudSink {
  /// Must throw on failure — that is how [CloudLedger.flush] knows to keep the
  /// row and try it again later.
  Future<void> send(CloudRecord record);
}

class CloudLedger {
  CloudLedger._();

  /// Set once at start-up by whatever backend is compiled in. While it is null
  /// every event is still recorded — it simply waits.
  static CloudSink? sink;

  /// The `outbox.entity` value that marks a row as one of these events rather
  /// than a future data-sync row. Both kinds share the table and its index.
  static const entity = 'account_event';

  /// After this many failures a row is left alone. A permanently rejected event
  /// — rules tightened, project deleted, account disabled — must not spin on
  /// every app start forever; `outbox.error` keeps the reason for whoever looks.
  static const maxAttempts = 8;

  static bool _draining = false;

  static Database? get _db => AppDb.instance.isOpen ? AppDb.instance.db : null;

  /// Queues an event. Never throws, never touches the network on this call.
  static Future<void> record(
    CloudEventKind kind, {
    required String accountId,
    String? phone,
    Map<String, Object?> extra = const {},
  }) async {
    final d = _db;
    if (d == null) return;
    try {
      await d.insert('outbox', {
        'id': newId(),
        'entity': entity,
        'entity_id': accountId,
        'op': 'insert',
        'payload_json': jsonEncode({
          'kind': kind.name,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
          ...extra,
        }),
        'created_at': nowMs(),
        'attempts': 0,
      });
    } catch (_) {
      // A row that exists only for the owner's convenience is never worth
      // failing somebody's sign-in for.
      return;
    }
    if (sink != null) unawaited(flush());
  }

  /// Sends everything pending, oldest first. Safe to call as often as you like:
  /// a second call while one is in flight returns at once.
  static Future<void> flush() async {
    final s = sink;
    final d = _db;
    if (s == null || d == null || _draining) return;
    _draining = true;
    try {
      final rows = await d.query(
        'outbox',
        where: 'entity = ? AND synced_at IS NULL AND attempts < ?',
        whereArgs: [entity, maxAttempts],
        orderBy: 'created_at ASC',
        limit: 200,
      );
      for (final row in rows) {
        final rec = _fromRow(row);
        try {
          await s.send(rec);
          await d.update('outbox', {'synced_at': nowMs(), 'error': null},
              where: 'id = ?', whereArgs: [rec.id]);
        } catch (e) {
          await d.update('outbox', {'attempts': rec.attempts + 1, 'error': e.toString()},
              where: 'id = ?', whereArgs: [rec.id]);
          // One failure is almost always "no network", and the rest of the
          // queue would fail the same way. Stopping also keeps the owner's list
          // in the order things happened.
          break;
        }
      }
    } catch (_) {
      // Draining is best-effort by design.
    } finally {
      _draining = false;
    }
  }

  static CloudRecord _fromRow(Map<String, Object?> row) {
    var payload = const <String, Object?>{};
    final raw = row['payload_json'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) payload = decoded.cast<String, Object?>();
      } catch (_) {
        // A row written by a newer build than this one. Send what can be read.
      }
    }
    final data = Map<String, Object?>.of(payload)..remove('kind');
    return CloudRecord(
      id: row['id'] as String,
      kind: (payload['kind'] as String?) ?? 'unknown',
      accountId: (row['entity_id'] as String?) ?? '',
      data: data,
      createdAt: asInt(row['created_at']),
      attempts: asInt(row['attempts']),
    );
  }

  /// Waiting, given up, and already delivered. Surfaced in Settings so the
  /// state of the queue is a thing you can look at rather than guess at.
  static Future<({int waiting, int stuck, int sent})> status() async {
    final d = _db;
    if (d == null) return (waiting: 0, stuck: 0, sent: 0);
    final r = await d.rawQuery('''
      SELECT
        SUM(CASE WHEN synced_at IS NULL AND attempts <  ? THEN 1 ELSE 0 END) w,
        SUM(CASE WHEN synced_at IS NULL AND attempts >= ? THEN 1 ELSE 0 END) k,
        SUM(CASE WHEN synced_at IS NOT NULL              THEN 1 ELSE 0 END) s
      FROM outbox WHERE entity = ?
    ''', [maxAttempts, maxAttempts, entity]);
    final row = r.first;
    return (waiting: asInt(row['w']), stuck: asInt(row['k']), sent: asInt(row['s']));
  }

  /// Reads the queue back without sending it. This is what makes today's build
  /// worth anything: the events are already being kept, so a support call can be
  /// answered from the device itself long before a backend exists.
  static Future<List<CloudRecord>> recent({int limit = 200}) async {
    final d = _db;
    if (d == null) return const [];
    final rows = await d.query('outbox',
        where: 'entity = ?', whereArgs: [entity], orderBy: 'created_at DESC', limit: limit);
    return rows.map(_fromRow).toList();
  }

  /// Drops rows that have been delivered. Without this the outbox grows for the
  /// life of the install; with it, a device keeps a month of history and the
  /// owner's copy keeps the rest.
  static Future<void> prune({Duration keepSent = const Duration(days: 30)}) async {
    final d = _db;
    if (d == null) return;
    await d.delete('outbox',
        where: 'entity = ? AND synced_at IS NOT NULL AND synced_at < ?',
        whereArgs: [entity, nowMs() - keepSent.inMilliseconds]);
  }

  /// Deletes this account's queued events. Called from "Delete my account", for
  /// the obvious reason that a deletion which leaves the trail behind is not a
  /// deletion. The `accountDeleted` event is recorded after this, not before.
  static Future<void> forget(String accountId) async {
    final d = _db;
    if (d == null) return;
    await d.delete('outbox',
        where: 'entity = ? AND entity_id = ?', whereArgs: [entity, accountId]);
  }
}
