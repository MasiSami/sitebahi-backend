/// Shared UI building blocks.
///
/// Every screen is assembled from these so the app looks like one product and
/// so a design tweak lands everywhere at once. Nothing here holds business
/// logic and nothing here touches the database.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';

// ---------------------------------------------------------------------------
// layout
// ---------------------------------------------------------------------------

/// Centres content and caps its width on desktop so a 27" monitor does not get
/// 2000 px long text lines.
class PageBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsets padding;
  const PageBody({
    super.key,
    required this.child,
    this.maxWidth = 1180,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 32),
  });

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// A bordered surface. [onTap] makes it a proper button — with a pointer cursor
/// on desktop and an ink ripple on touch.
class SbCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsets padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final bool shadow;

  const SbCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = R.card,
    this.shadow = false,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final r = BorderRadius.circular(radius);
    final body = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? th.colorScheme.surface,
        borderRadius: r,
        border: Border.all(color: borderColor ?? th.colorScheme.outline),
        boxShadow: shadow ? kSoftShadow : null,
      ),
      child: onTap == null && onLongPress == null
          ? body
          : Material(
              color: Colors.transparent,
              borderRadius: r,
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                borderRadius: r,
                child: body,
              ),
            ),
    );
  }
}

/// Section heading with an optional trailing action.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final IconData? icon;
  final EdgeInsets padding;

  const SectionTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.icon,
    this.padding = const EdgeInsets.only(bottom: 10, top: 4),
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: Tint.onPrimary(context)),
            Gap.s,
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: th.textTheme.titleMedium),
                if (subtitle != null) Text(subtitle!, style: th.textTheme.bodySmall),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// status + labels
// ---------------------------------------------------------------------------

/// The 🟢 / 🔴 dot on a site card.
class StatusDot extends StatelessWidget {
  final StatusTone tone;
  final double size;
  const StatusDot(this.tone, {super.key, this.size = 10});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: tone.color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: tone.color.withValues(alpha: .35), blurRadius: 6, spreadRadius: 1)],
        ),
      );
}

class StatusPill extends StatelessWidget {
  final StatusTone tone;
  final String? label;
  final bool dense;
  const StatusPill(this.tone, {super.key, this.label, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: dark ? tone.color.withValues(alpha: .18) : tone.tint,
        borderRadius: R.rChip,
      ),
      // The dot stays the saturated tone; the label does not — at 10.5px it needs
      // 4.5:1, and tone.color manages 3.0:1 on its own light tint.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(tone, size: dense ? 6 : 7),
          const SizedBox(width: 6),
          Text(
            label ?? tone.label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11.5,
              fontWeight: FontWeight.w600,
              color: tone.ink(context),
              letterSpacing: .1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Neutral label chip (category, unit, vendor…).
class TagChip extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? color;
  const TagChip(this.text, {super.key, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final c = color ?? th.colorScheme.onSurfaceVariant;
    // The wash stays the caller's colour; the 11.5px label and 12px glyph take
    // its readable counterpart. A semantic green on its own 10% wash is 3.0:1,
    // and this text is far too small for that. A caller that already hands in a
    // resolved ink (the default onSurfaceVariant) keeps it.
    final ink = Tint.inkOf(context, c);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .10),
        borderRadius: R.rChip,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: ink), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: ink)),
        ],
      ),
    );
  }
}

/// PRO lock marker.
class ProChip extends StatelessWidget {
  final String text;
  const ProChip({super.key, this.text = 'PRO'});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppColor.primaryDeep, Color(0xFF9A3412)]),
          borderRadius: R.rChip,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_rounded, size: 10, color: Colors.white),
            const SizedBox(width: 3),
            Text(text,
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: .4)),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
// numbers
// ---------------------------------------------------------------------------

/// Label above a money figure. The workhorse of every totals card.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? valueColor;
  final IconData? icon;
  final CrossAxisAlignment align;
  final double valueSize;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.sub,
    this.valueColor,
    this.icon,
    this.align = CrossAxisAlignment.start,
    this.valueSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 12, color: th.textTheme.bodySmall?.color), const SizedBox(width: 4)],
            Text(label.toUpperCase(), style: th.textTheme.labelSmall?.copyWith(letterSpacing: .5)),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: valueSize,
            fontWeight: FontWeight.w700,
            color: valueColor ?? th.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (sub != null) Text(sub!, style: th.textTheme.labelSmall),
      ],
    );
  }
}

/// `Label ................ ₹value` — the row every ledger and PDF-like list uses.
class MoneyRow extends StatelessWidget {
  final String label;
  final int paise;
  final String? note;
  final bool bold;
  final bool negative;
  final Color? color;
  final IconData? icon;
  final VoidCallback? onTap;

  const MoneyRow({
    super.key,
    required this.label,
    required this.paise,
    this.note,
    this.bold = false,
    this.negative = false,
    this.color,
    this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: th.textTheme.bodySmall?.color), Gap.s],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: bold
                        ? th.textTheme.titleSmall
                        : th.textTheme.bodyMedium?.copyWith(color: th.colorScheme.onSurface)),
                if (note != null) Text(note!, style: th.textTheme.labelSmall),
              ],
            ),
          ),
          Gap.s,
          Text(
            '${negative && paise > 0 ? '−' : ''}${Fmt.money(paise)}',
            style: TextStyle(
              fontSize: bold ? 15.5 : 14,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: color ?? (negative ? AppColor.danger : th.colorScheme.onSurface),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: R.rInput, child: row);
  }
}

/// Thin progress bar with an optional percentage caption.
class MiniProgress extends StatelessWidget {
  final double percent; // 0..100
  final Color? color;
  final double height;
  final bool showLabel;
  const MiniProgress(this.percent, {super.key, this.color, this.height = 6, this.showLabel = false});

  @override
  Widget build(BuildContext context) {
    final p = (percent / 100).clamp(0.0, 1.0);
    final c = color ?? (percent >= 100 ? AppColor.success : AppColor.primary);
    final ink = Tint.inkOf(context, c);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: p,
        minHeight: height,
        color: c,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
    if (!showLabel) return bar;
    return Row(
      children: [
        Expanded(child: bar),
        Gap.s,
        Text(Fmt.pct(percent),
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: ink)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// inputs
// ---------------------------------------------------------------------------

/// Allows digits with at most one decimal point (and an optional leading `-`).
///
/// Scanned by hand rather than with `^-?\d*\.?\d*$`, which is what this used to
/// be. That pattern has two `\d*` either side of an optional `.`, so on text that
/// fails to match — digits followed by one stray character, exactly what a paste
/// of the wrong thing looks like — the engine tries every way of splitting the
/// digits between them: quadratic in the length. A formatter runs on the UI
/// thread for every keystroke *and* for every paste, so a few thousand pasted
/// characters is a visible freeze rather than a rejected edit. One pass over the
/// code units cannot behave that way.
///
/// [_maxLen] is a backstop for the same reason. Nothing legitimate needs it —
/// thirteen integer digits is ten thousand crore — but without it a megabyte
/// pasted into an amount field is accepted, and the cost then moves to laying the
/// text out, where this class can no longer help.
class DecimalFormatter extends TextInputFormatter {
  final bool allowNegative;
  final int decimals;
  const DecimalFormatter({this.allowNegative = false, this.decimals = 4});

  static const _maxLen = 24;

  static const _dash = 0x2D;
  static const _dot = 0x2E;
  static const _zero = 0x30;
  static const _nine = 0x39;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final t = now.text;
    if (t.isEmpty) return now;
    if (t.length > _maxLen) return old;

    var i = 0;
    if (allowNegative && t.codeUnitAt(0) == _dash) i = 1;

    // -1 until a decimal point is seen, then the count of digits after it.
    var afterDot = -1;
    for (; i < t.length; i++) {
      final c = t.codeUnitAt(i);
      if (c >= _zero && c <= _nine) {
        if (afterDot >= 0 && ++afterDot > decimals) return old;
        continue;
      }
      // A second point, a letter, a space, a Devanagari digit: reject the edit
      // rather than silently dropping the character, so the field never shows
      // something different from what was typed.
      if (c == _dot && afterDot < 0) {
        afterDot = 0;
        continue;
      }
      return old;
    }
    return now;
  }
}

/// Labelled text field with consistent spacing. Wired for keyboard-first use:
/// Tab moves on, Enter submits.
class SbField extends StatelessWidget {
  final TextEditingController? controller;
  final String label;
  final String? hint;
  final String? helper;
  final String? prefixText;
  final String? suffixText;
  final IconData? icon;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? formatters;
  final int maxLines;
  final bool autofocus;
  final bool enabled;
  final bool readOnly;
  final String? initialValue;
  final TextInputAction? action;
  final void Function(String)? onChanged;
  final void Function(String)? onSubmitted;
  final VoidCallback? onTap;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final TextCapitalization capitalization;

  const SbField({
    super.key,
    this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.prefixText,
    this.suffixText,
    this.icon,
    this.suffix,
    this.keyboardType,
    this.formatters,
    this.maxLines = 1,
    this.autofocus = false,
    this.enabled = true,
    this.readOnly = false,
    this.initialValue,
    this.action,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.validator,
    this.focusNode,
    this.capitalization = TextCapitalization.sentences,
  });

  /// Money field: accepts `1,25,000`, `2cr`, `50k` — parse with [Money.parse].
  factory SbField.money({
    Key? key,
    TextEditingController? controller,
    required String label,
    String? hint,
    String? helper,
    bool autofocus = false,
    bool enabled = true,
    void Function(String)? onChanged,
    void Function(String)? onSubmitted,
    TextInputAction? action,
    FocusNode? focusNode,
  }) =>
      SbField(
        key: key,
        controller: controller,
        label: label,
        hint: hint ?? '0',
        helper: helper,
        prefixText: '₹ ',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: autofocus,
        enabled: enabled,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        action: action,
        focusNode: focusNode,
        capitalization: TextCapitalization.none,
      );

  /// Plain number field.
  factory SbField.number({
    Key? key,
    TextEditingController? controller,
    required String label,
    String? hint,
    String? helper,
    String? suffixText,
    bool autofocus = false,
    bool enabled = true,
    bool allowNegative = false,
    int decimals = 4,
    void Function(String)? onChanged,
    void Function(String)? onSubmitted,
    TextInputAction? action,
    FocusNode? focusNode,
    String? initialValue,
    String? Function(String?)? validator,
  }) =>
      SbField(
        key: key,
        controller: controller,
        label: label,
        hint: hint,
        helper: helper,
        suffixText: suffixText,
        initialValue: initialValue,
        keyboardType: TextInputType.numberWithOptions(decimal: decimals > 0, signed: allowNegative),
        formatters: [DecimalFormatter(allowNegative: allowNegative, decimals: decimals)],
        autofocus: autofocus,
        enabled: enabled,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        action: action,
        focusNode: focusNode,
        validator: validator,
        capitalization: TextCapitalization.none,
      );

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        initialValue: controller == null ? initialValue : null,
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: enabled,
        readOnly: readOnly,
        onTap: onTap,
        maxLines: maxLines,
        minLines: maxLines > 1 ? maxLines : null,
        keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
        inputFormatters: formatters,
        textCapitalization: capitalization,
        textInputAction: action ?? (maxLines > 1 ? TextInputAction.newline : TextInputAction.next),
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        validator: validator,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          helperMaxLines: 2,
          prefixText: prefixText,
          suffixText: suffixText,
          prefixIcon: icon == null ? null : Icon(icon, size: 19),
          suffixIcon: suffix,
        ),
      );
}

/// A password field with an eye.
///
/// It lives here rather than beside the login screen because a password is typed
/// in three places — logging in, signing up, and changing it from Settings — and
/// a field that hides its own text is exactly the kind of thing that goes subtly
/// wrong when it is written twice.
///
/// The eye is not a nicety. On a phone keyboard a password typed blind is a wrong
/// password, and five wrong passwords is a lockout, so being able to look is what
/// keeps people out of the lockout.
class SbPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool autofocus;

  /// True while choosing a new password, false while proving an old one. It only
  /// changes which autofill hint the platform password manager is given — offer
  /// to save, versus offer to fill.
  final bool newPassword;
  final void Function(String)? onSubmitted;

  const SbPasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.autofocus = false,
    this.newPassword = false,
    this.onSubmitted,
  });

  @override
  State<SbPasswordField> createState() => _SbPasswordFieldState();
}

class _SbPasswordFieldState extends State<SbPasswordField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      obscureText: !_show,
      enableSuggestions: false,
      autocorrect: false,
      // Lets the platform password manager offer to save a new one and fill an
      // old one. Nothing about this app can remember a password for them.
      autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
      textInputAction: TextInputAction.go,
      onSubmitted: widget.onSubmitted,
      style: th.textTheme.bodyLarge?.copyWith(color: th.colorScheme.onSurface, fontSize: 15.5),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
        suffixIcon: IconButton(
          onPressed: () => setState(() => _show = !_show),
          tooltip: _show ? 'Hide password' : 'Show password',
          // The AppBar-style fix, for the same reason: a theme-level
          // iconButtonTheme cannot reach an icon inside an InputDecoration
          // either, so the contrast is set at the call site.
          style: Tint.iconAction(context),
          icon: Icon(
            _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 19,
          ),
        ),
      ),
    );
  }
}

/// Search box for the sites page. Filters in memory, so it fires on every
/// keystroke without any debounce.
class SearchBox extends StatefulWidget {
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  const SearchBox({
    super.key,
    required this.onChanged,
    this.value = '',
    this.hint = 'Search sites by name, city, client…',
    this.autofocus = false,
  });

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          hintText: widget.hint,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _c.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _c.clear();
                    widget.onChanged('');
                    setState(() {});
                  },
                ),
        ),
      );
}

/// Horizontal single-choice chip row (status filters, groups, tabs).
class ChipRow<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final EdgeInsets padding;
  const ChipRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (final (v, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: v == value,
                label: Text(label),
                onSelected: (_) => onChanged(v),
                showCheckmark: false,
                selectedColor: Tint.primary(context),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: v == value ? FontWeight.w600 : FontWeight.w500,
                  color: v == value ? Tint.onPrimary(context) : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                side: BorderSide(
                  color: v == value ? AppColor.primary : Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Labelled dropdown.
class SbDropdown<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final IconData? icon;
  final String? helper;
  final bool enabled;

  const SbDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.icon,
    this.helper,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          prefixIcon: icon == null ? null : Icon(icon, size: 19),
        ),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurface),
        items: [
          for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: enabled ? onChanged : null,
      );
}

/// Date picker as a read-only field.
class DateField extends StatelessWidget {
  final String label;
  final int? value; // epoch millis
  final ValueChanged<int?> onChanged;
  final bool clearable;
  final int? firstYear;
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.clearable = true,
    this.firstYear,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;
    return InkWell(
      borderRadius: R.rInput,
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: v == null ? now : DateTime.fromMillisecondsSinceEpoch(v),
          firstDate: DateTime(firstYear ?? 2015),
          lastDate: DateTime(now.year + 10),
        );
        if (picked != null) onChanged(dayKey(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.event_rounded, size: 19),
          suffixIcon: clearable && v != null
              ? IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => onChanged(null),
                )
              : const Icon(Icons.expand_more_rounded, size: 20),
        ),
        child: Text(
          v == null ? 'Not set' : Fmt.dateNum(v),
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: v == null ? Theme.of(context).textTheme.bodySmall?.color : Theme.of(context).colorScheme.onSurface,
              ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// states
// ---------------------------------------------------------------------------

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 28, vertical: compact ? 24 : 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 52 : 68,
              height: compact ? 52 : 68,
              decoration: BoxDecoration(
                color: AppColor.primary.withValues(alpha: .10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: compact ? 24 : 30, color: Tint.onPrimary(context)),
            ),
            Gap.l,
            Text(title, textAlign: TextAlign.center, style: th.textTheme.titleMedium),
            if (message != null) ...[
              Gap.xs,
              Text(message!, textAlign: TextAlign.center, style: th.textTheme.bodyMedium),
            ],
            if (actionLabel != null && onAction != null) ...[
              Gap.l,
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class LoadingState extends StatelessWidget {
  final String? message;
  const LoadingState({super.key, this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.6, color: Tint.onPrimary(context)),
            ),
            if (message != null) ...[Gap.m, Text(message!, style: Theme.of(context).textTheme.bodySmall)],
          ],
        ),
      );
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final String title;
  const ErrorState({super.key, required this.message, this.onRetry, this.title = 'Something went wrong'});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 40, color: AppColor.danger),
              Gap.m,
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Gap.xs,
              Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
              if (onRetry != null) ...[
                Gap.l,
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      );
}

/// Banner shown where a paid feature would be. Never hides the feature's
/// existence — it explains what unlocking gives you.
class LockedBanner extends StatelessWidget {
  final String message;
  final VoidCallback onUpgrade;
  final String cta;
  const LockedBanner({super.key, required this.message, required this.onUpgrade, this.cta = 'See plans'});

  @override
  Widget build(BuildContext context) {
    return SbCard(
      color: Tint.primary(context),
      borderColor: AppColor.primary.withValues(alpha: .35),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(Icons.workspace_premium_rounded, color: Tint.onPrimary(context), size: 22),
          Gap.m,
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Tint.onPrimary(context),
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
          Gap.s,
          FilledButton(
            onPressed: onUpgrade,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
            child: Text(cta),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// feedback helpers
// ---------------------------------------------------------------------------

void showSnack(BuildContext context, String message, {bool error = false, SnackBarAction? action}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Row(
      children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            size: 18, color: error ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC)),
        Gap.s,
        Expanded(child: Text(message)),
      ],
    ),
    action: action,
    duration: Duration(seconds: error ? 5 : 3),
    margin: const EdgeInsets.all(12),
  ));
}

/// Yes/no dialog. Returns false when dismissed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String yes = 'Confirm',
  String no = 'Cancel',
  bool destructive = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message, style: Theme.of(c).textTheme.bodyLarge),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          style: destructive ? FilledButton.styleFrom(backgroundColor: AppColor.dangerDeep) : null,
          child: Text(yes),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Bottom sheet on phones, centred dialog on desktop — same content either way.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
  double maxWidth = 560,
}) {
  final desktop = MediaQuery.sizeOf(context).width >= Bp.medium;
  if (desktop) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.sizeOf(c).height * .88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 8, 8),
                child: Row(
                  children: [
                    Expanded(child: Text(title, style: Theme.of(c).textTheme.titleLarge)),
                    IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: builder(c),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(title, style: Theme.of(c).textTheme.titleLarge),
            ),
            builder(c),
          ],
        ),
      ),
    ),
  );
}

/// Action list in a sheet (the "…" menu on cards) — a centred dialog on desktop,
/// a bottom sheet on phones.
///
/// The list scrolls and the sheet is allowed past the default height cap. It was
/// neither before, so a menu of seven actions was silently cut off at the bottom
/// of the screen and the last two — "Reports & export" and "Delete site" — could
/// not be reached at all.
Future<T?> showActionSheet<T>(
  BuildContext context, {
  String? title,
  required List<SheetAction<T>> actions,
}) {
  Widget header(BuildContext c, {required bool dialog}) => Padding(
        padding: EdgeInsets.fromLTRB(20, dialog ? 18 : 4, dialog ? 8 : 20, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title!,
                style: Theme.of(c).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (dialog) IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close_rounded)),
          ],
        ),
      );

  List<Widget> items(BuildContext c) => [
        for (final a in actions)
          ListTile(
            leading: Icon(a.icon, color: a.destructive ? AppColor.danger : null),
            title: Text(a.label,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: a.destructive ? Tint.onDanger(context) : null,
                )),
            subtitle: a.note == null ? null : Text(a.note!),
            onTap: () => Navigator.pop(c, a.value),
          ),
      ];

  if (MediaQuery.sizeOf(context).width >= Bp.medium) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 400, maxHeight: MediaQuery.sizeOf(c).height * .86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null) ...[
                header(c, dialog: true),
                const Divider(height: 1),
              ],
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(mainAxisSize: MainAxisSize.min, children: items(c)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    // Without this the sheet is capped at 9/16 of the screen and a long menu
    // loses its last entries off the bottom edge.
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) header(c, dialog: false),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: items(c)),
            ),
          ),
          Gap.s,
        ],
      ),
    ),
  );
}

class SheetAction<T> {
  final IconData icon;
  final String label;
  final String? note;
  final T value;
  final bool destructive;
  const SheetAction({
    required this.icon,
    required this.label,
    required this.value,
    this.note,
    this.destructive = false,
  });
}

// ---------------------------------------------------------------------------
// misc
// ---------------------------------------------------------------------------

/// Initials avatar, used for the profile and for labour rows.
class Avatar extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  const Avatar(this.text, {super.key, this.size = 40, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Tint.onPrimary(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: .14), shape: BoxShape.circle),
      child: Text(
        text.isEmpty ? '?' : text,
        style: TextStyle(fontSize: size * .38, fontWeight: FontWeight.w700, color: c),
      ),
    );
  }
}

/// Wraps a scroll view so a pull-to-refresh works on touch while desktop still
/// gets an explicit refresh button in the app bar.
class RefreshWrap extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  const RefreshWrap({super.key, required this.onRefresh, required this.child});

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: onRefresh,
        color: AppColor.primary,
        child: child,
      );
}

/// Responsive grid that fills the width with cards of a sane minimum size.
class AutoGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTileWidth;
  final double spacing;
  final double? tileHeight;
  const AutoGrid({
    super.key,
    required this.children,
    this.minTileWidth = 320,
    this.spacing = 12,
    this.tileHeight,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (c, box) {
          final cols = (box.maxWidth / minTileWidth).floor().clamp(1, 4);
          final w = (box.maxWidth - spacing * (cols - 1)) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final child in children)
                SizedBox(width: w, height: tileHeight, child: child),
            ],
          );
        },
      );
}
