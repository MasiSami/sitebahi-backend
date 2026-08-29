/// The three ways a photo gets in.
///
/// The requirement is blunt: gallery, this device, and take a photo — on a phone
/// and on a PC. The two upload routes must therefore be offered unconditionally,
/// and the camera line only when there is a camera to open. These tests hold the
/// sheet to that, because the two screens that add photos both go through it and
/// a quiet regression there would take a whole route away from the user.
///
/// The tests run on a desktop VM with no webcam reachable through the test
/// messenger, so the camera probe answers "no" and the camera line is absent.
/// That is the interesting case anyway: even with no camera at all, a user must
/// still have both upload routes.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/services/attachments.dart';
import 'package:sitebahi/ui/photo_source.dart';

import 'helpers.dart';

/// A button that opens the sheet and remembers what came back, which is all the
/// screens using it really do.
class _Host extends StatefulWidget {
  final bool includeFiles;
  const _Host({this.includeFiles = false});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  PhotoSource? picked;
  bool asked = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              final r = await askPhotoSource(context, title: 'Add a photo', includeFiles: widget.includeFiles);
              setState(() {
                picked = r;
                asked = true;
              });
            },
            child: Text(picked == null ? (asked ? 'cancelled' : 'open') : picked!.name),
          ),
        ),
      );
}

Future<void> openSheet(WidgetTester tester, {required Size size, bool includeFiles = false}) async {
  await pumpAt(tester, _Host(includeFiles: includeFiles), size: size);
  await tester.tap(find.text('open'));
  // The camera probe is a plugin round-trip, and a platform reply never arrives
  // inside a widget test's fake-async zone. Advancing past its two-second
  // timeout is what lets the sheet open here — and is the same path a PC with a
  // stuck camera driver would take.
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  useInMemoryDb();

  group('where a photo comes from', () {
    testWidgets('offers gallery and this device on a phone-sized window', (tester) async {
      await openSheet(tester, size: phoneSize);
      expect(find.text('Upload from gallery'), findsOneWidget);
      expect(find.text('Upload from this device'), findsOneWidget);
    });

    testWidgets('offers the same two in the desktop dialog', (tester) async {
      await openSheet(tester, size: desktopSize);
      expect(find.text('Upload from gallery'), findsOneWidget);
      expect(find.text('Upload from this device'), findsOneWidget);
    });

    testWidgets('keeps a plain file out of the photo sheet', (tester) async {
      // The day strip is for photos. Offering "any file" there would put a
      // spreadsheet in a photo strip, so only the documents vault asks for it.
      await openSheet(tester, size: phoneSize);
      expect(find.text('Upload a file'), findsNothing);
    });

    testWidgets('adds the file route where documents are filed', (tester) async {
      await openSheet(tester, size: phoneSize, includeFiles: true);
      expect(find.text('Upload a file'), findsOneWidget);
    });

    testWidgets('returns the route that was tapped', (tester) async {
      await openSheet(tester, size: phoneSize);
      await tester.tap(find.text('Upload from this device'));
      await tester.pumpAndSettle();
      expect(find.text('device'), findsOneWidget);
    });

    testWidgets('returns nothing when the sheet is dismissed', (tester) async {
      await openSheet(tester, size: desktopSize);
      // Escape closes the desktop dialog, which is a cancel and not a choice.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('cancelled'), findsOneWidget);
    });
  });

  group('which camera route applies', () {
    test('a phone hands the job to its own camera app, a PC does not', () {
      // `systemCamera` decides between image_picker and the in-app preview. On
      // this test machine it must be false, or a PC would be sent to a camera
      // app that does not exist.
      expect(Attachments.systemCamera, isFalse);
    });
  });
}
