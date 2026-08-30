/// SITEBAHI design system.
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

class AppColor {
  const AppColor._();

  static const primary = Color(0xFFF97316); // safety amber
  static const primaryDark = Color(0xFFEA580C);

  /// Orange-700, and the only orange in here that is safe against white.
  ///
  /// White on [primary] is 2.80:1 and on [primaryDark] 3.56:1; read the other
  /// way round — orange text on a white card — they are 2.64:1 and 3.56:1. Both
  /// are under the 4.5:1 a small label needs. This one is 5.18:1 either way, so
  /// it does two jobs: the brand ink for text and icons in light mode, and the
  /// fill under any white text too small to clear the large-text bar.
  /// contrast_test.dart is what found it.
  static const primaryDeep = Color(0xFFC2410C);

  static const primaryTint = Color(0xFFFFF4EC);

  static const ink = Color(0xFF0F172A);
  static const body = Color(0xFF334155);

  /// Slate-600, not slate-500. Every secondary label in the app is this colour,
  /// and at slate-500 (#64748B) it landed on 4.40:1 against the cards and
  /// 4.48:1 against the page — a hair under the 4.5:1 the guideline asks for, in
  /// eighty-odd places. This is 7.1:1 on white and still clearly a step quieter
  /// than [body]. contrast_test.dart is what found it.
  static const muted = Color(0xFF475569);

  /// Gray-500, not slate-400. Slate-400 (#94A3B8) is 2.56:1 on a white card, and
  /// that is what the home screen's quick-action labels, "Nothing paid yet",
  /// every chevron and every empty-state glyph were set in — legible if you
  /// looked for them, invisible at a glance. This is 4.8:1 and still a clear step
  /// lighter than [muted].
  static const faint = Color(0xFF6B7280);

  static const bg = Color(0xFFF7F8FA);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE5E7EB);

  static const success = Color(0xFF16A34A);
  static const successTint = Color(0xFFDCFCE7);
  /// A green dark enough to carry white text: white on [success] is 3.30:1,
  /// on this 4.55:1. Fills only — as ink use [Tint.onSuccess].
  static const successDeep = Color(0xFF15803D);
  static const danger = Color(0xFFDC2626);
  static const dangerTint = Color(0xFFFEE2E2);
  /// A red dark enough to carry white text: white on [danger] is 4.40:1 —
  /// just under the bar for a 10px count badge — on this 5.95:1.
  static const dangerDeep = Color(0xFFB91C1C);
  static const warning = Color(0xFFF59E0B);
  static const warningTint = Color(0xFFFEF3C7);
  static const info = Color(0xFF2563EB);
  static const infoTint = Color(0xFFDBEAFE);

  // dark surfaces
  static const dBg = Color(0xFF0B1220);
  static const dSurface = Color(0xFF151E2E);
  static const dBorder = Color(0xFF25314A);
  static const dInk = Color(0xFFF1F5F9);
  static const dBody = Color(0xFFCBD5E1);
  static const dMuted = Color(0xFF94A3B8);
  static const dFaint = Color(0xFF7C8AA0);

  // Dark counterparts of the five tints above. The first two are the values the
  // theme already uses for primaryContainer and errorContainer, so a tinted
  // panel and a Material container of the same role do not disagree.
  static const dPrimaryTint = Color(0xFF3A2412);
  static const dSuccessTint = Color(0xFF10291C);
  static const dDangerTint = Color(0xFF3A1414);
  static const dWarningTint = Color(0xFF3A2A0E);
  static const dInfoTint = Color(0xFF12233F);

  /// Amber accent for text and icons sitting on [dPrimaryTint]; [primaryDark] is
  /// too dark against it.
  static const dPrimaryInk = Color(0xFFFFD5B5);
}

/// Tinted panels and secondary label colours, resolved against the live theme.
///
/// A tint is a *surface*, and the text drawn on it comes from the theme — which
/// in dark mode is near-white. Painting the light tint underneath, which is what
/// a bare `AppColor.primaryTint` does, leaves the panel perfectly legible in
/// light mode and blank in dark mode. That is exactly what happened to the money
/// cards on the home, site and day screens: cream card, cream-white numbers.
///
/// The same trap in reverse applies to `AppColor.muted`, `faint` and `body`.
/// They are dark slate, so on a dark card they disappear. Every one of them has
/// a counterpart here.
///
/// Rule of thumb: if a colour is being used as a *background*, or as text on a
/// surface this widget does not itself paint, take it from here and not from
/// [AppColor].
class Tint {
  const Tint._();

  static bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  static Color primary(BuildContext c) => _dark(c) ? AppColor.dPrimaryTint : AppColor.primaryTint;
  static Color success(BuildContext c) => _dark(c) ? AppColor.dSuccessTint : AppColor.successTint;
  static Color danger(BuildContext c) => _dark(c) ? AppColor.dDangerTint : AppColor.dangerTint;
  static Color warning(BuildContext c) => _dark(c) ? AppColor.dWarningTint : AppColor.warningTint;
  static Color info(BuildContext c) => _dark(c) ? AppColor.dInfoTint : AppColor.infoTint;

  /// Secondary label colour — captions, units, "3 days ago".
  static Color muted(BuildContext c) => _dark(c) ? AppColor.dMuted : AppColor.muted;

  /// Tertiary: chevrons, empty-state icons, disabled marks.
  static Color faint(BuildContext c) => _dark(c) ? AppColor.dFaint : AppColor.faint;

  /// Body copy set explicitly rather than through the text theme.
  static Color body(BuildContext c) => _dark(c) ? AppColor.dBody : AppColor.body;

  /// Amber accent for text and icons that sit on [primary] — and on plain white,
  /// which is where [AppColor.primary] itself is too light to read.
  static Color onPrimary(BuildContext c) => _dark(c) ? AppColor.dPrimaryInk : AppColor.primaryDeep;

  /// Ink for the "careful" notes that sit on [warning]. The light value is
  /// amber-800, which on the dark tint is all but invisible.
  static Color onWarning(BuildContext c) => _dark(c) ? const Color(0xFFFCD34D) : const Color(0xFF92400E);

  /// Ink for text on [success], [danger] and [info].
  static Color onSuccess(BuildContext c) => _dark(c) ? const Color(0xFF4ADE80) : const Color(0xFF166534);
  static Color onDanger(BuildContext c) => _dark(c) ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);
  static Color onInfo(BuildContext c) => _dark(c) ? const Color(0xFF93C5FD) : const Color(0xFF1E40AF);

  /// Foreground for a control that is switched off. Flutter's M3 default is
  /// [ColorScheme.onSurface] at 38%, which over white is #A4A7AE — 2.42:1, the
  /// only finding the readability audit had left. WCAG exempts inactive
  /// controls, but a greyed "clear history" the user cannot find is still a bug.
  /// At 55% the same blend is #7B7F8A, 4.01:1, and still reads as switched off
  /// next to the 15.6:1 of live ink.
  static Color disabled(BuildContext c) =>
      (_dark(c) ? AppColor.dInk : AppColor.ink).withValues(alpha: .55);

  /// Style for an [IconButton] that can be switched off. [AppBar] rebuilds the
  /// [IconButtonThemeData] for its own leading and actions and overwrites the
  /// foreground it finds there, so an app-bar action cannot inherit
  /// [Tint.disabled] from the theme — it has to be handed the style directly.
  /// Only the disabled colour is set, so the enabled one still comes from the
  /// app bar.
  static ButtonStyle iconAction(BuildContext c) =>
      IconButton.styleFrom(disabledForegroundColor: disabled(c));

  /// The readable counterpart of a saturated fill, for the very common case
  /// where one variable is both the wash behind a chip and the words on it.
  ///
  /// The fill is fine as a fill. As *text* the same value is 3.30:1 for green on
  /// a white card, 2.15:1 for amber and 2.64:1 for the brand orange — so the
  /// pattern `Container(color: c.withValues(alpha: .12), child: Text(…, color: c))`
  /// was unreadable everywhere it appeared. Pass the fill through here for the
  /// text and icon, and leave the wash alone.
  ///
  /// Anything not recognised is returned untouched: a caller that already hands
  /// in a resolved ink keeps it.
  static Color inkOf(BuildContext c, Color fill) {
    if (fill == AppColor.success) return onSuccess(c);
    if (fill == AppColor.danger) return onDanger(c);
    if (fill == AppColor.warning) return onWarning(c);
    if (fill == AppColor.info) return onInfo(c);
    if (fill == AppColor.primary || fill == AppColor.primaryDark) return onPrimary(c);
    return fill;
  }
}

/// Semantic status used by sites, bills, tasks.
enum StatusTone { active, inactive, delayed, completed, pending }

extension StatusToneX on StatusTone {
  Color get color => switch (this) {
        StatusTone.active => AppColor.success,
        StatusTone.inactive => AppColor.danger,
        StatusTone.delayed => AppColor.warning,
        StatusTone.completed => AppColor.info,
        StatusTone.pending => AppColor.muted,
      };

  Color get tint => switch (this) {
        StatusTone.active => AppColor.successTint,
        StatusTone.inactive => AppColor.dangerTint,
        StatusTone.delayed => AppColor.warningTint,
        StatusTone.completed => AppColor.infoTint,
        StatusTone.pending => const Color(0xFFF1F5F9),
      };

  /// Readable ink for a pill of this tone.
  ///
  /// [color] is the dot colour: fully saturated, and as text it only manages
  /// 3.0:1 on its own light tint and 3.97:1 on the dark one. These are the same
  /// inks the rest of the app uses on a tinted panel.
  Color ink(BuildContext c) => switch (this) {
        StatusTone.active => Tint.onSuccess(c),
        StatusTone.inactive => Tint.onDanger(c),
        StatusTone.delayed => Tint.onWarning(c),
        StatusTone.completed => Tint.onInfo(c),
        StatusTone.pending => Tint.body(c),
      };

  String get label => switch (this) {
        StatusTone.active => 'Active',
        StatusTone.inactive => 'Inactive',
        StatusTone.delayed => 'Delayed',
        StatusTone.completed => 'Completed',
        StatusTone.pending => 'Pending',
      };
}

StatusTone toneOf(String raw) => switch (raw) {
      'active' => StatusTone.active,
      'inactive' => StatusTone.inactive,
      'delayed' => StatusTone.delayed,
      'completed' => StatusTone.completed,
      _ => StatusTone.pending,
    };

class Gap {
  const Gap._();
  static const xs = SizedBox(height: 4, width: 4);
  static const s = SizedBox(height: 8, width: 8);
  static const m = SizedBox(height: 12, width: 12);
  static const l = SizedBox(height: 16, width: 16);
  static const xl = SizedBox(height: 24, width: 24);
  static const xxl = SizedBox(height: 32, width: 32);
}

class R {
  const R._();
  static const card = 16.0;
  static const input = 12.0;
  static const chip = 999.0;
  static final rCard = BorderRadius.circular(card);
  static final rInput = BorderRadius.circular(input);
  static final rChip = BorderRadius.circular(chip);
}

/// Breakpoints. Phone is the primary target; >= 900 gets the sidebar shell.
class Bp {
  const Bp._();
  static const compact = 600.0;
  static const medium = 900.0;
  static const expanded = 1200.0;

  static bool isPhone(BuildContext c) => MediaQuery.sizeOf(c).width < medium;
  static bool isTablet(BuildContext c) {
    final w = MediaQuery.sizeOf(c).width;
    return w >= compact && w < medium;
  }

  static bool isDesktop(BuildContext c) => MediaQuery.sizeOf(c).width >= medium;

  /// Responsive column count for the sites grid.
  static int cols(double width) {
    if (width >= 1600) return 4;
    if (width >= 1150) return 3;
    if (width >= 700) return 2;
    return 1;
  }
}

class AppTheme {
  const AppTheme._();

  static const font = 'Poppins';

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final surface = isDark ? AppColor.dSurface : AppColor.surface;
    final bg = isDark ? AppColor.dBg : AppColor.bg;
    final border = isDark ? AppColor.dBorder : AppColor.border;
    final ink = isDark ? AppColor.dInk : AppColor.ink;
    final body = isDark ? AppColor.dBody : AppColor.body;
    final muted = isDark ? AppColor.dMuted : AppColor.muted;

    /// The brand as *ink*. The orange that works on a page is not the orange
    /// that works as text on it: [AppColor.primary] is 2.64:1 on a white card
    /// and [AppColor.primaryDark] 3.56:1, both short of the 4.5:1 a 13px label
    /// needs. This is the pair `Tint.onPrimary` hands out, kept here too so the
    /// widgets whose colours come from the theme agree with the ones that do not.
    final brandInk = isDark ? AppColor.dPrimaryInk : AppColor.primaryDeep;

    final scheme = ColorScheme(
      brightness: b,
      primary: AppColor.primary,
      onPrimary: Colors.white,
      primaryContainer: isDark ? AppColor.dPrimaryTint : AppColor.primaryTint,
      onPrimaryContainer: isDark ? AppColor.dPrimaryInk : AppColor.primaryDeep,
      secondary: AppColor.info,
      onSecondary: Colors.white,
      error: AppColor.danger,
      onError: Colors.white,
      errorContainer: isDark ? AppColor.dDangerTint : AppColor.dangerTint,
      onErrorContainer: isDark ? const Color(0xFFFFC9C9) : const Color(0xFF991B1B),
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: body,
      surfaceContainerLowest: bg,
      surfaceContainerLow: isDark ? const Color(0xFF101827) : const Color(0xFFFCFCFD),
      surfaceContainer: surface,
      surfaceContainerHigh: isDark ? const Color(0xFF1B2537) : const Color(0xFFF4F5F7),
      surfaceContainerHighest: isDark ? const Color(0xFF212D42) : const Color(0xFFEDEFF3),
      outline: border,
      outlineVariant: border,
      shadow: Colors.black,
      scrim: Colors.black54,
      inverseSurface: isDark ? AppColor.surface : AppColor.ink,
      onInverseSurface: isDark ? AppColor.ink : Colors.white,
      inversePrimary: AppColor.primaryDark,
    );

    TextStyle t(double size, FontWeight w, {Color? c, double? h, double? ls}) => TextStyle(
          fontFamily: font,
          fontSize: size,
          fontWeight: w,
          color: c ?? ink,
          height: h,
          letterSpacing: ls,
          // ledger numbers must line up in columns
          fontFeatures: const [FontFeature.tabularFigures()],
        );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      fontFamily: font,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: TextTheme(
        displaySmall: t(30, FontWeight.w700),
        headlineMedium: t(24, FontWeight.w700),
        headlineSmall: t(20, FontWeight.w600),
        titleLarge: t(18, FontWeight.w600),
        titleMedium: t(16, FontWeight.w600),
        titleSmall: t(14, FontWeight.w600),
        bodyLarge: t(15, FontWeight.w400, c: body, h: 1.45),
        bodyMedium: t(13.5, FontWeight.w400, c: body, h: 1.45),
        bodySmall: t(12, FontWeight.w400, c: muted, h: 1.4),
        labelLarge: t(14, FontWeight.w600),
        labelMedium: t(12, FontWeight.w500, c: muted),
        labelSmall: t(11, FontWeight.w500, c: muted, ls: .2),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: .5,
        centerTitle: false,
        titleTextStyle: t(18, FontWeight.w600),
        shape: Border(bottom: BorderSide(color: border)),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: R.rCard, side: BorderSide(color: border)),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF101827) : const Color(0xFFF9FAFB),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: t(14, FontWeight.w400, c: muted),
        labelStyle: t(13, FontWeight.w500, c: muted),
        floatingLabelStyle: t(13, FontWeight.w500, c: brandInk),
        border: OutlineInputBorder(borderRadius: R.rInput, borderSide: BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: R.rInput, borderSide: BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(
          borderRadius: R.rInput,
          borderSide: const BorderSide(color: AppColor.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(borderRadius: R.rInput, borderSide: const BorderSide(color: AppColor.danger)),
        focusedErrorBorder:
            OutlineInputBorder(borderRadius: R.rInput, borderSide: const BorderSide(color: AppColor.danger, width: 1.6)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // Not [AppColor.primary]: a 14.5px label is not "large text" whichever
          // way you read the guideline, and white on the brand orange is 2.80:1
          // — the single biggest group in the audit, 37 labels across both
          // themes. On primaryDeep the same white is 5.18:1.
          backgroundColor: AppColor.primaryDeep,
          foregroundColor: Colors.white,
          // 38% of ink on the 12% grey of a disabled fill is 1.9:1; 55% is 3.15:1.
          disabledForegroundColor: ink.withValues(alpha: .55),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: R.rInput),
          textStyle: t(14.5, FontWeight.w600, c: Colors.white),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          disabledForegroundColor: ink.withValues(alpha: .55),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: R.rInput),
          textStyle: t(14.5, FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: brandInk,
          disabledForegroundColor: ink.withValues(alpha: .55),
          textStyle: t(14, FontWeight.w600, c: brandInk),
          minimumSize: const Size(0, 40),
        ),
      ),
      // Disabled icons, for every icon button that is not an app-bar action —
      // see [Tint.disabled] for the arithmetic and [Tint.iconAction] for why the
      // app bar needs its own hand-off. Null for every other state lets
      // ButtonStyleButton fall through to its own default.
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? ink.withValues(alpha: .55) : null,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColor.primaryDeep,
        foregroundColor: Colors.white,
        elevation: 2,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? const Color(0xFF1B2537) : const Color(0xFFF1F5F9),
        side: BorderSide(color: border),
        labelStyle: t(12.5, FontWeight.w500, c: body),
        shape: RoundedRectangleBorder(borderRadius: R.rChip),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: t(15, FontWeight.w500),
        subtitleTextStyle: t(12.5, FontWeight.w400, c: muted),
        iconColor: muted,
        shape: RoundedRectangleBorder(borderRadius: R.rInput),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: isDark ? AppColor.dPrimaryTint : AppColor.primaryTint,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStatePropertyAll(t(11.5, FontWeight.w500, c: muted)),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 23, color: s.contains(WidgetState.selected) ? brandInk : muted),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColor.ink,
        contentTextStyle: t(13.5, FontWeight.w500, c: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: R.rInput),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: t(18, FontWeight.w600),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        showDragHandle: true,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: brandInk,
        unselectedLabelColor: muted,
        indicatorColor: AppColor.primary,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: border,
        labelStyle: t(13.5, FontWeight.w600),
        unselectedLabelStyle: t(13.5, FontWeight.w500, c: muted),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColor.primary,
        linearMinHeight: 7,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : (isDark ? AppColor.dMuted : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColor.primary : (isDark ? AppColor.dBorder : const Color(0xFFD1D5DB)),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: AppColor.ink, borderRadius: R.rInput),
        textStyle: t(12, FontWeight.w500, c: Colors.white),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(8),
        thumbColor: WidgetStatePropertyAll(muted.withValues(alpha: .35)),
      ),
    );
  }
}

/// Soft card shadow — used sparingly (never inside long scroll lists).
const kSoftShadow = [
  BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2)),
];
