/// SITEBAHI — construction site management and money tracking.
///
/// One entry point for Android, iOS, Windows, macOS and Linux. There is no
/// platform branch here: the database picks its own engine ([AppDb.open]) and
/// the UI picks its own layout at 900 px ([AppShell]).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app/app.dart';
import 'app/state.dart';
import 'services/events_api.dart';
import 'services/password_reset.dart';
import 'services/reset_mailer.dart';
import 'services/backend_api.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The database is opened by AppState.boot() from inside the widget tree, not
  // here, so a failure to open it surfaces as a readable message on the boot
  // screen with a retry button instead of a grey rectangle before first frame.

  // Nothing is sent by this call. It attaches the sink and asks the outbox to
  // drain in the background; with no endpoint compiled in it does nothing at
  // all, and either way it cannot delay the first frame or fail the launch.
  EventUpload.install();

  // Which of the two forgotten-password routes this build offers, decided once,
  // here, from whether there is an endpoint to ask.
  //
  // Set only when there is one, and deliberately so: `beginPasswordReset` reads
  // this exact field to choose between "a code has been emailed to you" and "ask
  // the owner for a code", and a mailer that is present but cannot possibly work
  // would make it promise an email no endpoint was ever going to send. A build
  // with no endpoint leaves it null and behaves exactly as every build before
  // this one did — the WhatsApp route, which needs no network at all.
  //
  // Nothing is sent from here either. The object is inert until somebody taps
  // Get code.
  if (BackendApi.isConfigured) {
    ResetMailer.mailer = const EndpointResetMailer();
  } else if (EndpointResetMailer.isConfigured) {
    ResetMailer.mailer = const EndpointResetMailer();
  }

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState(),
      child: const SiteBahiApp(),
    ),
  );
}
