import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/app/app.dart';
import 'package:sitebahi/app/state.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('SiteBahiApp boots without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppState(),
        child: const SiteBahiApp(),
      ),
    );
    // Just pump one frame to verify the widget tree renders
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
