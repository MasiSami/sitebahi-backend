/// SITEBAHI design system.
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

class AppColor {
  const AppColor._();

  static const primary = Color(0xFFF97316); // safety amber
  static const primaryDark = Color(0xFFEA580C);
  static const primaryTint = Color(0xFFFFF4EC);

  static const ink = Color(0xFF0F172A);
  static const body = Color(0xFF334155);
  static const muted = Color(0xFF64748B);
  static const faint = Color(0xFF94A3B8);

  static const bg = Color(0xFFF7F8FA);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE5E7EB);

  static const success = Color(0xFF16A34A);
  static const successTint = Color(0xFFDCFCE7);
  static const danger = Color(0xFFDC2626);
  static const dangerTint = Color(0xFFFEE2E2);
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

    final scheme = ColorScheme(
      brightness: b,
      primary: AppColor.primary,
      onPrimary: Colors.white,
      primaryContainer: isDark ? const Color(0xFF3A2412) : AppColor.primaryTint,
      onPrimaryContainer: isDark ? const Color(0xFFFFD5B5) : AppColor.primaryDark,
      secondary: AppColor.info,
      onSecondary: Colors.white,
      error: AppColor.danger,
      onError: Colors.white,
      errorContainer: isDark ? const Color(0xFF3A1414) : AppColor.dangerTint,
      onErrorContainer: isDark ? const Color(0xFFFFC9C9) : AppColor.danger,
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
        floatingLabelStyle: t(13, FontWeight.w500, c: AppColor.primary),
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
          backgroundColor: AppColor.primary,
          foregroundColor: Colors.white,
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
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: R.rInput),
          textStyle: t(14.5, FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColor.primaryDark,
          textStyle: t(14, FontWeight.w600, c: AppColor.primaryDark),
          minimumSize: const Size(0, 40),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColor.primary,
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
        indicatorColor: isDark ? const Color(0xFF3A2412) : AppColor.primaryTint,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStatePropertyAll(t(11.5, FontWeight.w500, c: muted)),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 23, color: s.contains(WidgetState.selected) ? AppColor.primaryDark : muted),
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
        labelColor: AppColor.primaryDark,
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
