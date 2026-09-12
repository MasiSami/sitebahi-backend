/// The wire between a user's device and the owner's list.
///
/// WHAT THIS IS FOR
/// The ledger never leaves the phone. But the owner has to be able to answer
/// three questions that no local database can answer, because they are about
/// other people's devices: who signed up, who is still using it, and who paid
/// how much. [CloudLedger] has been queueing exactly those events since the
/// offline builds; this file is the piece that finally sends them, and the piece
/// that reads them back on the owner's own screen.
///
/// WHY A PLAIN HTTPS ENDPOINT AND NOT A FIREBASE SDK
/// One URL, POST in, GET out. That is enough for what the owner needs, and it
/// costs nothing and adds no dependency: `dart:io`'s HttpClient is already there
/// on Android, iOS, Windows, macOS and Linux, which is every platform this app
/// ships to.
///
/// It also means the backend is replaceable without touching the app. The one
/// documented in docs/OWNER-BACKEND.md is a Google Apps Script web app writing
/// rows into a Google Sheet — free, no credit card, no project to create, and
/// the owner reads their users in a spreadsheet they already know how to use. A
/// Firestore or a rented server can take its place later by answering the same
/// two requests.
///
/// HOW MUCH THE SIGNATURE IS WORTH, HONESTLY
/// Every POST carries an HMAC over its own body, keyed with the activation
/// secret and prefixed `event-v1|` to keep it apart from the codes and coupons
/// that share that secret. That secret is compiled into the app, so anybody who
/// takes an APK apart can extract it and post events that verify. The signature
/// is a filter against noise — crawlers, port scans, a stale build with a
/// mangled body — and not a proof of identity. It is written down here rather
/// than implied because the difference matters the day something odd appears in
/// the sheet.
///
/// The owner key is the opposite: it is NOT in the app. It lives in the script's
/// own properties and in the owner's head, is typed once into Master admin on
/// their device, and is the only thing that can read the list back. A build
/// handed to a hundred users can write and cannot read.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

import '../core/config.dart';
import 'cloud_ledger.dart';

/// Wraps up whether the events are going anywhere, so the UI can say so instead
/// of leaving the owner to guess.
enum UploadState {
  /// No endpoint was compiled in. Events queue on the device and Master admin
  /// shows that device's own history — which is all a one-device install needs.
  offline,

  /// An endpoint is configured and the sink is live.
  live,
}

class EventUpload {
  EventUpload._();

  static UploadState state = UploadState.offline;

  /// The endpoint, or empty. Kept here rather than read from [AppConfig] at every
  /// call site so that a test can point it somewhere else.
  static String url = AppConfig.backendUrl.isNotEmpty
      ? AppConfig.backendUrl
      : AppConfig.eventsUrl;

  /// Installs the sink and drains whatever has been waiting. Called once from
  /// `main`, before the first frame; it must not be able to delay start-up, so
  /// the drain is deliberately not awaited.
  static void install() {
    if (url.isEmpty) {
      state = UploadState.offline;
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.isScheme('https')) {
      // http:// is refused rather than allowed with a warning. These events name
      // people and say what they paid; sending them in the clear over somebody
      // else's wifi is not a thing to leave to a flag.
      state = UploadState.offline;
      return;
    }
    CloudLedger.sink = HttpEventSink(uri);
    state = UploadState.live;
    unawaited(CloudLedger.flush());
  }
}

/// Posts one event. Throws on anything that is not a 2xx, because that is how
/// [CloudLedger.flush] knows to keep the row and try again later.
class HttpEventSink implements CloudSink {
  HttpEventSink(this.endpoint, {this.timeout = const Duration(seconds: 20)});

  final Uri endpoint;
  final Duration timeout;

  @override
  Future<void> send(CloudRecord record) async {
    final body = jsonEncode({
      'app': AppConfig.appName,
      'id': record.id,
      ...record.toWire(),
    });
    // The signature goes in the query string as well as in a header.
    //
    // Not belt-and-braces: an Apps Script web app cannot read request headers at
    // all — `doPost(e)` is handed `e.parameter` and `e.postData` and nothing
    // else — so a header-only signature would be unverifiable by the very
    // backend this ships with. The header stays because a real server later on
    // is the place a signature belongs, and both cover the same bytes.
    final signature = eventSignature(body);
    final signed = endpoint.replace(queryParameters: {
      ...endpoint.queryParameters,
      'sig': signature,
    });
    checkReply(await httpPostText(signed, body, timeout: timeout, signature: signature));
  }

  /// Throws unless the endpoint actually said it wrote the row.
  ///
  /// This exists because of one thing an Apps Script web app cannot do: set an
  /// HTTP status code. A rejected request is answered with Google's own HTML error
  /// page **at status 200**, and a web app deployed to "Only myself" answers
  /// Google's sign-in page the same way. [httpPostText] throws on a bad status and
  /// so throws on neither. Before this check, both of those were read as a
  /// successful send — [CloudLedger.flush] marked the row `synced_at` and dropped
  /// it from the outbox. An owner who picked the wrong access setting lost every
  /// event they would ever record and saw an empty Master admin screen with
  /// nothing anywhere to say why.
  ///
  /// Throwing is what keeps the row in the outbox to be tried again, which is also
  /// what makes a server-side rate limit safe to add: `throttled` means later, not
  /// never, and only [CloudLedger]'s own attempt ceiling ends the retrying.
  @visibleForTesting
  static void checkReply(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const EventsApiError(_notJsonMessage);
    }
    if (decoded is! Map) throw const EventsApiError(_notJsonMessage);
    final m = decoded.cast<String, Object?>();
    // `true` and not `== true`-ish: Apps Script sends the string "true" about half
    // the time when a value has been through a spreadsheet cell, and a reply this
    // app cannot read confidently is one it must not act on.
    if (m['ok'] == true) return;
    final err = '${m['error'] ?? 'refused'}';
    throw EventsApiError(switch (err) {
      // Not an error the owner needs to see, but still not a write: the endpoint
      // is asking for this row later. Worded plainly because it can appear beside
      // a queue count on the sync screen.
      'throttled' => 'The owner\'s endpoint is busy and asked for this record '
          'later. It is still saved on this device and will go up on its own.',
      'unknown-action' => 'The owner\'s endpoint is an older version that does not '
          'accept this record. It stays saved on this device.',
      'bad signature' => 'This app and the owner\'s endpoint do not agree on how to '
          'prove a request, so nothing was recorded up there.',
      'empty body' || 'body too large' =>
        'The owner\'s endpoint would not read this record. It stays saved on this '
            'device.',
      _ => 'The owner\'s endpoint did not record this ($err). It stays saved on '
          'this device.',
    });
  }

  static const _notJsonMessage =
      'The owner\'s endpoint answered with something that is not JSON, so there is '
      'no telling whether it saved anything. Most often that means the web app was '
      'deployed with access set to anything other than Anyone.';
}

/// Reads the owner's list back. Only ever called from Master admin, and only
/// with a key the owner typed in.
class EventsApi {
  EventsApi._();

  /// Fetches the newest events first.
  ///
  /// Returns [CloudRecord]s — the same shape the local queue produces — so the
  /// screen that shows them does not care whether it is looking at one device's
  /// history or every device's.
  static Future<List<CloudRecord>> fetch({
    required String ownerKey,
    int limit = 500,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final base = Uri.tryParse(EventUpload.url);
    if (base == null || EventUpload.url.isEmpty) {
      throw const EventsApiError('This build has no owner endpoint, so there is nothing to fetch.');
    }
    final uri = base.replace(queryParameters: {
      ...base.queryParameters,
      'key': ownerKey,
      'limit': '$limit',
    });
    final text = await httpGetText(uri, timeout: timeout);
    return parseEvents(text);
  }

  /// Turns whatever the endpoint said into records.
  ///
  /// Split out from [fetch] because this is the half that can be wrong in
  /// interesting ways — a bare list, a wrapped list, a sign-in page, a string
  /// where a number belongs — and it is the half worth testing without a socket.
  static List<CloudRecord> parseEvents(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const EventsApiError('The endpoint answered with something that is not JSON.');
    }
    final list = decoded is List
        ? decoded
        : decoded is Map && decoded['events'] is List
            ? decoded['events'] as List
            : null;
    if (list == null) {
      // An Apps Script web app cannot set an HTTP status code — every reply it
      // composes is a 200 — so a refusal arrives as a body and not as a 403. It
      // has to be read here, because "that key is wrong" and "nobody has signed
      // up yet" must never look the same on the owner's screen.
      if (decoded is Map && decoded['ok'] == false) {
        final why = decoded['error'];
        throw EventsApiError(switch (why) {
          'refused' => 'That owner key was refused.',
          String s when s.isNotEmpty => 'The endpoint refused: $s',
          _ => 'The endpoint refused the request.',
        });
      }
      // The commonest cause by far, and worth naming: an Apps Script that was
      // deployed to "Only myself" answers a sign-in page instead of JSON.
      throw const EventsApiError(
          'The endpoint did not answer with a list of events. If it is an Apps '
          'Script, check that it is deployed with access set to "Anyone".');
    }
    return list.whereType<Map>().map(recordFromJson).toList();
  }

  /// One row of the sheet, as a record. `data` is whatever else was on the row,
  /// so a column the owner's script starts sending tomorrow arrives intact
  /// instead of being dropped by a reader that predates it.
  static CloudRecord recordFromJson(Map raw) {
    final m = raw.cast<String, Object?>();
    final data = Map<String, Object?>.of(m)
      ..remove('event')
      ..remove('account')
      ..remove('at')
      ..remove('id')
      ..remove('app');
    return CloudRecord(
      id: (m['id'] as String?) ?? '',
      kind: (m['event'] as String?) ?? 'unknown',
      accountId: (m['account'] as String?) ?? '',
      data: data,
      createdAt: _asInt(m['at']),
      attempts: 0,
    );
  }

  static int _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }
}

/// A message fit to put on screen. Everything thrown out of this file is one of
/// these, so the Master admin screen never has to show a socket exception.
class EventsApiError implements Exception {
  const EventsApiError(this.message);
  final String message;
  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// the two requests
// ---------------------------------------------------------------------------

/// Signs [body] with the shared secret. See the honesty note in the library doc:
/// this keeps junk out, it does not prove who sent it.
String eventSignature(String body) {
  final key = utf8.encode(AppConfig.activationSecret);
  return Hmac(sha256, key).convert(utf8.encode('event-v1|$body')).toString();
}

/// POSTs [body] as JSON and returns whatever came back.
///
/// Public, and returning the body rather than nothing, because two callers need
/// it: the event sink (which ignores the answer and only cares that it was a
/// 2xx) and `pay_gateway.dart` (which reads a payment link out of it). The Apps
/// Script quirks below are the reason this is not written twice.
///
/// [signature] goes in the `x-sitebahi-signature` header. The caller supplies it
/// rather than this function computing one, because the prefix differs per
/// purpose — `event-v1|` for an event, `pay-v1|` for a payment request — and a
/// signature over the wrong domain must not verify.
Future<String> httpPostText(
  Uri uri,
  String body, {
  required Duration timeout,
  String? signature,
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    // Apps Script answers a POST with a 302 to a googleusercontent.com URL that
    // carries the real response, so redirects have to be followed rather than
    // treated as the answer.
    final req = await client.postUrl(uri).timeout(timeout);
    req.followRedirects = true;
    req.maxRedirects = 5;
    req.headers.contentType = ContentType.json;
    if (signature != null) req.headers.set('x-sitebahi-signature', signature);
    req.write(body);
    final res = await req.close().timeout(timeout);
    final text = await utf8.decoder.bind(res).join().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw EventsApiError('The endpoint answered ${res.statusCode}. ${_short(text)}');
    }
    return text;
  } on EventsApiError {
    rethrow;
  } on TimeoutException {
    throw const EventsApiError('The endpoint did not answer in time.');
  } on SocketException {
    // The ordinary case, and not an error worth a red screen: a phone in a
    // basement. The row stays in the outbox and goes out later.
    throw const EventsApiError('No network.');
  } on HandshakeException {
    throw const EventsApiError('The secure connection to the endpoint failed.');
  } finally {
    client.close(force: true);
  }
}

Future<String> httpGetText(Uri uri, {required Duration timeout}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.getUrl(uri).timeout(timeout);
    req.followRedirects = true;
    req.maxRedirects = 5;
    final res = await req.close().timeout(timeout);
    final text = await utf8.decoder.bind(res).join().timeout(timeout);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const EventsApiError('That owner key was refused.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw EventsApiError('The endpoint answered ${res.statusCode}. ${_short(text)}');
    }
    return text;
  } on EventsApiError {
    rethrow;
  } on TimeoutException {
    throw const EventsApiError('The endpoint did not answer in time.');
  } on SocketException {
    throw const EventsApiError('No network. Connect and try again.');
  } on FormatException {
    throw const EventsApiError('The endpoint answered with something that is not JSON.');
  } finally {
    client.close(force: true);
  }
}

/// One line of whatever the server said, for a message a person has to read.
String _short(String s) {
  final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length <= 120 ? one : '${one.substring(0, 117)}...';
}
