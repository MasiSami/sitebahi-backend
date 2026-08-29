/// Proves the calculator works from all three input methods, not just one.
///
/// The user asked for exactly this: it has to work from a PC keyboard, a phone
/// keyboard or a mouse. The original report was that typing calculates fine but
/// tapping the keys with a mouse does nothing. A tap is `InkWell.onTap`, and the
/// only way to know whether the whole chain — hit test, insert at caret,
/// re-evaluate, repaint — actually runs is to drive it the way a mouse does and
/// read the display back. The keyboard half is held here too, so a change made
/// for one input method cannot quietly break another.
///
/// Every test names the platform it runs on, because `_typeMode` — and with it
/// whether the field can be typed into at all — differs between desktop and
/// phone.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/calc/catalog.dart';
import 'package:sitebahi/features/calc/basic_calc_page.dart';

import 'helpers.dart';

void main() {
  // Deliberately no `useInMemoryDb()`. This file is about input handling, and a
  // database write started *inside* a widget test can never finish: sqflite's FFI
  // future does not complete in the fake-async zone, so its 10-second lock-timeout
  // Timer stays pending and the harness fails the test with "A Timer is still
  // pending even after the widget tree was disposed". With no database open, the
  // history write throws immediately and the page swallows it, which is exactly
  // the behaviour a user with a full disk would get.

  final basic = CalcCatalog.byId('basic')!;

  /// The expression field is the only TextField on the page.
  String display(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  /// Whether the field refuses typing. On a PC it must never be read-only, or a
  /// keyboard cannot be used at all.
  bool readOnly(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).readOnly;

  /// Taps a keypad key by its printed label. `find.text` would also match the
  /// function chips, so this deliberately scopes to the keypad grid.
  Future<void> tapKey(WidgetTester tester, String label) async {
    final key = find.descendant(
      of: find.byType(InkWell),
      matching: find.text(label),
    );
    await tester.tap(key.first, warnIfMissed: true);
    await tester.pumpAndSettle();
  }

  /// Runs a test with the target platform pretended to be [platform].
  ///
  /// The override has to be set and cleared *inside* the test body: Flutter's
  /// `_verifyInvariants` compares debug variables before and after each test and
  /// throws "The value of a foundation debug variable was changed by the test" if
  /// a `tearDown` is what resets it.
  void testOn(TargetPlatform platform, String description,
      Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  group('keypad on desktop', () {
    testOn(TargetPlatform.windows, 'digits typed with the mouse reach the display',
        (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);
      expect(display(tester), isEmpty, reason: 'starts blank');

      await tapKey(tester, '7');
      expect(display(tester), '7');

      await tapKey(tester, '8');
      expect(display(tester), '78');
    });

    testOn(TargetPlatform.windows, 'a whole sum can be built and evaluated by mouse alone',
        (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tapKey(tester, '7');
      await tapKey(tester, '+');
      await tapKey(tester, '8');
      expect(display(tester), '7+8');

      await tapKey(tester, '=');
      expect(display(tester), '15');
    });

    testOn(TargetPlatform.windows, 'operators inserted by mouse are the ones the engine parses',
        (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tapKey(tester, '9');
      await tapKey(tester, '×');
      await tapKey(tester, '9');
      await tapKey(tester, '=');
      expect(display(tester), '81', reason: '× must lex as multiply');

      await tapKey(tester, 'C');
      await tapKey(tester, '8');
      await tapKey(tester, '÷');
      await tapKey(tester, '2');
      await tapKey(tester, '=');
      expect(display(tester), '4', reason: '÷ must lex as divide');
    });

    testOn(TargetPlatform.windows, 'C clears and ⌫ deletes one character', (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tapKey(tester, '1');
      await tapKey(tester, '2');
      await tapKey(tester, '3');
      expect(display(tester), '123');

      await tapKey(tester, '⌫');
      expect(display(tester), '12');

      await tapKey(tester, 'C');
      expect(display(tester), isEmpty);
    });

    testOn(TargetPlatform.windows, 'a digit after = starts a new sum, it does not append',
        (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tapKey(tester, '2');
      await tapKey(tester, '+');
      await tapKey(tester, '2');
      await tapKey(tester, '=');
      expect(display(tester), '4');

      await tapKey(tester, '5');
      expect(display(tester), '5', reason: 'not "45"');
    });

    testOn(TargetPlatform.windows, 'typing still works after the mouse has been used',
        (tester) async {
      // This is why the keypad sets canRequestFocus: false. If a key steals
      // focus, the physical keyboard goes dead after the first click.
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tapKey(tester, '4');
      await tester.enterText(find.byType(TextField).first, '4+4');
      await tester.pumpAndSettle();
      expect(display(tester), '4+4');

      await tapKey(tester, '=');
      expect(display(tester), '8');
    });
  });

  group('keypad on a phone', () {
    testOn(TargetPlatform.android, 'taps work with the system keyboard suppressed',
        (tester) async {
      // On a phone the field starts read-only so no system keyboard covers the
      // keypad — the keypad must still be the full input method.
      await pumpAt(tester, BasicCalcPage(def: basic), size: phoneSize);

      await tapKey(tester, '6');
      await tapKey(tester, '×');
      await tapKey(tester, '7');
      await tapKey(tester, '=');
      expect(display(tester), '42');
    });

    testOn(TargetPlatform.android, 'the keyboard button hands the field over to the phone keyboard',
        (tester) async {
      // Someone who would rather type "sqrt(2)" than hunt for it on the keypad
      // needs a way in, and on a phone that means asking for the system keyboard.
      await pumpAt(tester, BasicCalcPage(def: basic), size: phoneSize);
      expect(readOnly(tester), isTrue, reason: 'starts on the keypad');

      await tester.tap(find.byTooltip('Use the phone keyboard'));
      await tester.pumpAndSettle();
      expect(readOnly(tester), isFalse, reason: 'now the phone keyboard can type');

      await tester.enterText(find.byType(TextField).first, '15*4');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '60');
    });
  });

  /// The user asked for this explicitly: the calculator has to work from a PC
  /// keyboard, a phone keyboard or a mouse, any of the three. The mouse is
  /// covered above; this is the keyboard half.
  ///
  /// What a widget test can and cannot show here: `enterText` goes through the
  /// same text-input connection the operating system uses, so it proves the field
  /// accepts and evaluates typed text. It does not press physical keys — that is
  /// the engine's job and there is nothing of ours in between. Enter and Escape
  /// *are* ours, so those are driven as real key events.
  group('physical keyboard on a PC', () {
    testOn(TargetPlatform.windows, 'the field is editable and already focused', (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      expect(readOnly(tester), isFalse, reason: 'a read-only field ignores a keyboard entirely');
      expect(
        tester.widget<TextField>(find.byType(TextField).first).focusNode?.hasFocus,
        isTrue,
        reason: 'autofocus, so the first keystroke is not swallowed',
      );
    });

    testOn(TargetPlatform.windows, 'Enter works out the answer', (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tester.enterText(find.byType(TextField).first, '12*12');
      await tester.pumpAndSettle();
      expect(display(tester), '12*12', reason: 'typing is not evaluated as you go');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '144');
    });

    testOn(TargetPlatform.windows, 'Escape clears', (tester) async {
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tester.enterText(find.byType(TextField).first, '99+1');
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(display(tester), isEmpty);
    });

    testOn(TargetPlatform.windows, 'a function typed by name is worked out', (tester) async {
      // The whole point of an editable field over a keypad: sqrt and ^ can be
      // written out, with no hunting through chips.
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tester.enterText(find.byType(TextField).first, 'sqrt(16)+2^3');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '12');
    });

    testOn(TargetPlatform.windows, 'the grouped answer can be worked out again as it stands',
        (tester) async {
      // Answers are grouped Indian-style for reading, and a comma is also the
      // argument separator, so a result left in the field has to survive being
      // re-evaluated rather than turning into an argument list.
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tester.enterText(find.byType(TextField).first, '1234567.5+0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '12,34,567.5');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '12,34,567.5', reason: 'not 1234567.5 read as three arguments');
    });

    testOn(TargetPlatform.windows, 'the mouse can correct something that was typed',
        (tester) async {
      // Mixed input, which is how this is really used: type the sum, then reach
      // for the keypad to fix the tail of it.
      await pumpAt(tester, BasicCalcPage(def: basic), size: desktopSize);

      await tester.enterText(find.byType(TextField).first, '10+5');
      await tester.pumpAndSettle();

      await tapKey(tester, '⌫');
      await tapKey(tester, '7');
      expect(display(tester), '10+7');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(display(tester), '17');
    });
  });
}
