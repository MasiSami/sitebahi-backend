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

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The database is opened by AppState.boot() from inside the widget tree, not
  // here, so a failure to open it surfaces as a readable message on the boot
  // screen with a retry button instead of a grey rectangle before first frame.

  // Nothing is sent by this call. It attaches the sink and asks the outbox to
  // drain in the background; with no endpoint compiled in it does nothing at
  // all, and either way it cannot delay the first frame or fail the launch.
  EventUpload.install();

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
