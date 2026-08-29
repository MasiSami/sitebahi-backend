/// The six-box PIN input, shared by the lock screen and by the Settings sheet
/// that sets or changes the PIN.
///
/// Six boxes over *one* real text field. The field does the work — so a phone's
/// number pad, a PC keyboard, arrow keys, Ctrl+V and a mouse click all behave
/// exactly as they do in any other input — and the boxes are only what you see.
/// Six separate fields would break paste and fight a hardware keyboard, which
/// the standing rule for this app ("PC keyboard, phone keyboard or mouse — all
/// of them must work") makes unacceptable here as much as in the calculators.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';

class PinBoxes extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool autofocus;

  /// Paints the boxes red — used when the previous PIN was wrong, so the field
  /// itself says so and not only the line of text under it.
  final bool invalid;

  final ValueChanged<String>? onChanged;

  /// Fired the moment the sixth digit lands, and on Enter.
  final ValueChanged<String> onCompleted;

  const PinBoxes({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onCompleted,
    this.enabled = true,
    this.autofocus = true,
    this.invalid = false,
    this.onChanged,
  });

  @override
  State<PinBoxes> createState() => _PinBoxesState();
}

class _PinBoxesState extends State<PinBoxes> {
  @override
  void initState() {
    super.initState();
    // Both matter to what is drawn: the digits, and which box carries the caret.
    widget.controller.addListener(_redraw);
    widget.focusNode.addListener(_redraw);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_redraw);
    widget.focusNode.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Color _border(int i, int typed, bool focused, bool dark) {
    if (widget.invalid) return AppColor.danger.withValues(alpha: .7);
    if (i == typed && focused) return AppColor.primary;
    if (i < typed) return AppColor.primary.withValues(alpha: .45);
    return dark ? AppColor.dBorder : AppColor.border;
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final dark = th.brightness == Brightness.dark;
    final digits = widget.controller.text;
    final focused = widget.focusNode.hasFocus;

    return Stack(
      alignment: Alignment.center,
      children: [
        // The real input: full width so a click anywhere lands on it, invisible
        // so the boxes below are what the user sees.
        SizedBox(
          height: 56,
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            autofocus: widget.autofocus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            obscureText: false,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            style: const TextStyle(color: Colors.transparent, fontSize: 22),
            cursorColor: Colors.transparent,
            showCursor: false,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              counterText: '',
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: (v) {
              widget.onChanged?.call(v);
              if (v.length == 6) widget.onCompleted(v);
            },
            onSubmitted: widget.onCompleted,
          ),
        ),
        IgnorePointer(
          child: Row(
            children: [
              for (var i = 0; i < 6; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 5 ? 0 : 7),
                    child: Container(
                      height: 54,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: dark ? AppColor.dBg : const Color(0xFFF8FAFC),
                        borderRadius: R.rInput,
                        border: Border.all(
                          color: _border(i, digits.length, focused, dark),
                          width: i == digits.length && focused ? 1.8 : 1,
                        ),
                      ),
                      // A filled box shows a dot, not the digit. A PIN typed on
                      // a site with three people watching should not be legible
                      // from a metre away, and the digit adds nothing — the
                      // number pad already echoes each key press.
                      child: i < digits.length
                          ? Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: widget.invalid ? AppColor.danger : th.colorScheme.onSurface,
                              ),
                            )
                          : const Text(
                              '',
                              style: TextStyle(fontSize: 22, fontFeatures: [FontFeature.tabularFigures()]),
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
