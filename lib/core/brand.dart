/// The SITEBAHI mark, wordmark and app icon.
///
/// The logo is an "SB" monogram cut by window mullions — two blocky letters
/// with thin gaps running through them, the way a facade reads on a drawing.
///
/// It is drawn in code rather than shipped as an image, for two reasons. It is
/// sharp at every size, from a 16 px Windows tray icon to a 1024 px iOS icon,
/// with no asset weight and no blurry in-between. And `tool/gen_brand_assets`
/// paints the platform icon files with the very same functions the app paints
/// its own header with, so the launcher icon and the screen can never drift
/// apart — there is only one description of the logo in this repository.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'config.dart';
import 'theme.dart';

// ---------------------------------------------------------------------------
// geometry
// ---------------------------------------------------------------------------

// The mark is laid out once on a fixed grid and scaled to whatever box it is
// given. Every number below is in those grid units.
//
// The letters stand on y 4..96, so 92 units tall. Three horizontal bars of
// [_stroke] and two counters between them have to share those 92, and the
// counters must come out *larger* than the bars — 3×16 + 2×22 — or the letters
// fill in and read as a solid block instead of an S and a B. That single
// proportion is what the first two attempts at this logo got wrong.
const double _dw = 128; // design width
const double _dh = 100; // design height
const double _stroke = 16; // letter thickness
const double _cutWidth = 3.5; // width of a mullion gap

// The four grid lines the letters are built on.
const double _yTop = 12; // centre of the top bar    → covers  4..20
const double _yMid = 50; // centre of the waist      → covers 42..58
const double _yBot = 88; // centre of the bottom bar → covers 80..96
// …which leaves the two counter bands at y 20..42 and y 58..80.

/// The S: one polyline, stroked thick with mitred corners. Stroking rather
/// than filling an outline is what keeps it honest — the bars and the stems are
/// all exactly [_stroke] thick because they are the same stroke.
///
/// The endpoints sit on the outer edges (butt caps) and the mitre at each corner
/// fills the outer square, so the silhouette lands exactly on x 6..56, y 4..96.
final Path _sPath = Path()
  ..moveTo(56, _yTop) // top bar, right terminal
  ..lineTo(14, _yTop) // …running left
  ..lineTo(14, _yMid) // down the upper-left stem
  ..lineTo(48, _yMid) // across the waist
  ..lineTo(48, _yBot) // down the lower-right stem
  ..lineTo(6, _yBot); // bottom bar, left terminal

/// The B: a full-height stem plus two bowls, on x 64..122. Three subpaths so
/// the bowls' corners mitre instead of the whole letter being one long stroke.
final Path _bPath = Path()
  ..moveTo(72, 4)
  ..lineTo(72, 96) // the stem, edge to edge
  ..moveTo(72, _yTop)
  ..lineTo(114, _yTop)
  ..lineTo(114, _yMid)
  ..lineTo(72, _yMid) // upper bowl
  ..moveTo(72, _yMid)
  ..lineTo(114, _yMid)
  ..lineTo(114, _yBot)
  ..lineTo(72, _yBot); // lower bowl

/// The mullions: two verticals, two horizontals, one diagonal brace.
///
/// Each one is cut out of the letters, never painted on top, so the gaps show
/// whatever is behind the logo — white on the light theme, near black on the
/// dark one, the orange plate inside the app icon.
///
/// The rule that keeps this readable is that **a cut only ever crosses an
/// element, never runs along it**. Slicing a bar down its own length leaves two
/// hairlines and the eye stops seeing a letter. So the verticals are placed in
/// the gaps between the stems (the S's stems leave x 22..40 open, the B's leave
/// x 80..106) where they can only meet bars, and the horizontals are placed in
/// the counter bands (y 20..42 and 58..80) where they can only meet stems.
const _cuts = <({double x1, double y1, double x2, double y2})>[
  (x1: 31, y1: 2, x2: 31, y2: 98), // across the S's three bars
  (x1: 93, y1: 2, x2: 93, y2: 98), // across the B's three bars
  (x1: 2, y1: 31, x2: 126, y2: 31), // across every upper stem
  (x1: 2, y1: 69, x2: 126, y2: 69), // across every lower stem
  (x1: 3, y1: 23, x2: 23, y2: 3), // the brace, through the S's shoulder
];

// ---------------------------------------------------------------------------
// painting
// ---------------------------------------------------------------------------

/// Paints the monogram to fit [size], centred, in [color].
///
/// The mullions are cut with [BlendMode.dstOut] inside a `saveLayer`, which is
/// why this works on any background: the gaps are genuinely transparent rather
/// than being painted in an assumed background colour.
void paintSbMark(Canvas canvas, Size size, {Color color = AppColor.primary}) {
  if (size.shortestSide <= 0) return;
  final k = math.min(size.width / _dw, size.height / _dh);

  canvas.save();
  canvas.translate((size.width - _dw * k) / 2, (size.height - _dh * k) / 2);
  canvas.scale(k);

  // The layer is the letters and nothing else, so a cut that strays off a
  // letter into empty space has nothing to erase and simply does not show.
  canvas.saveLayer(const Rect.fromLTWH(-4, -4, _dw + 8, _dh + 8), Paint());

  final ink = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = _stroke
    ..strokeJoin = StrokeJoin.miter
    ..strokeCap = StrokeCap.butt
    ..isAntiAlias = true;
  canvas.drawPath(_sPath, ink);
  canvas.drawPath(_bPath, ink);

  final gap = Paint()
    ..blendMode = BlendMode.dstOut
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = _cutWidth
    ..strokeCap = StrokeCap.butt
    ..isAntiAlias = true;
  for (final c in _cuts) {
    canvas.drawLine(Offset(c.x1, c.y1), Offset(c.x2, c.y2), gap);
  }

  canvas.restore(); // the layer
  canvas.restore(); // the transform
}

/// Paints the app icon: an orange plate with the monogram cut out of white, so
/// the mullions read orange. Used for every launcher icon and for the badge in
/// the app's own chrome.
///
/// [radiusFactor] is a fraction of the shorter side — 0 for a square (iOS masks
/// its own corners and rejects transparency), ~0.22 for the squircle Android
/// and Windows expect. [inset] is the breathing room around the mark, also a
/// fraction; Android's adaptive foreground needs a lot of it because the system
/// crops and animates the layer.
void paintSbAppIcon(
  Canvas canvas,
  Size size, {
  double radiusFactor = .22,
  double inset = .15,
  bool plate = true,
  Color mark = Colors.white,
}) {
  final rect = Offset.zero & size;
  if (plate) {
    final r = radiusFactor <= 0 ? 0.0 : size.shortestSide * radiusFactor;
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFB8A3C), AppColor.primary, Color(0xFFE2590A)],
        stops: [0, .55, 1],
      ).createShader(rect);
    if (r <= 0) {
      canvas.drawRect(rect, paint);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)), paint);
    }
  }
  final pad = size.shortestSide * inset;
  canvas.save();
  canvas.translate(pad, pad);
  paintSbMark(canvas, Size(size.width - pad * 2, size.height - pad * 2), color: mark);
  canvas.restore();
}

// ---------------------------------------------------------------------------
// widgets
// ---------------------------------------------------------------------------

class _MarkPainter extends CustomPainter {
  final Color color;
  const _MarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) => paintSbMark(canvas, size, color: color);

  @override
  bool shouldRepaint(covariant _MarkPainter old) => old.color != color;
}

class _IconPainter extends CustomPainter {
  final double radiusFactor;
  const _IconPainter(this.radiusFactor);

  @override
  void paint(Canvas canvas, Size size) => paintSbAppIcon(canvas, size, radiusFactor: radiusFactor);

  @override
  bool shouldRepaint(covariant _IconPainter old) => old.radiusFactor != radiusFactor;
}

/// The bare monogram, no plate. [height] drives the size; the width follows the
/// mark's own proportions.
class SbMark extends StatelessWidget {
  final double height;
  final Color? color;
  const SbMark({super.key, this.height = 40, this.color});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(height * _dw / _dh, height),
        painter: _MarkPainter(color ?? AppColor.primary),
        isComplex: true,
        willChange: false,
      );
}

/// The app icon as a widget — the same orange plate that sits on the home
/// screen, for places in the app that refer to the app itself.
class SbAppIcon extends StatelessWidget {
  final double size;
  final bool shadow;
  const SbAppIcon({super.key, this.size = 40, this.shadow = false});

  @override
  Widget build(BuildContext context) {
    final icon = CustomPaint(
      size: Size.square(size),
      painter: const _IconPainter(.24),
      isComplex: true,
      willChange: false,
    );
    if (!shadow) return icon;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .24),
        boxShadow: [
          BoxShadow(
            color: AppColor.primary.withValues(alpha: .34),
            blurRadius: size * .30,
            offset: Offset(0, size * .11),
          ),
        ],
      ),
      child: icon,
    );
  }
}

/// "SiteBahi" set the way the logo sets it — mixed case, tight, one weight.
///
/// The product name elsewhere is [AppConfig.appName] in capitals, because that
/// is what the installer, the window title and the Android label carry. This is
/// the logotype, and it only ever appears next to the mark.
class SbWordmark extends StatelessWidget {
  final double size;
  final Color? color;
  const SbWordmark({super.key, this.size = 26, this.color});

  @override
  Widget build(BuildContext context) => Text(
        'SiteBahi',
        style: TextStyle(
          fontFamily: AppTheme.font,
          fontSize: size,
          height: 1.05,
          fontWeight: FontWeight.w700,
          letterSpacing: size * -.012,
          color: color ?? Theme.of(context).colorScheme.onSurface,
        ),
      );
}

/// Mark and wordmark side by side, as on the logo sheet.
class SbLogo extends StatelessWidget {
  final double height;
  final Color? markColor;
  final Color? textColor;
  const SbLogo({super.key, this.height = 34, this.markColor, this.textColor});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SbMark(height: height, color: markColor),
          SizedBox(width: height * .26),
          SbWordmark(size: height * .82, color: textColor),
        ],
      );
}

/// The stacked lockup used on the splash and the sign-in screen: plate, name,
/// tagline.
class SbBrandBlock extends StatelessWidget {
  final bool compact;
  final Color? textColor;
  final Color? subColor;
  const SbBrandBlock({super.key, this.compact = false, this.textColor, this.subColor});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      children: [
        SbAppIcon(size: compact ? 60 : 78, shadow: true),
        SizedBox(height: compact ? 14 : 18),
        SbWordmark(size: compact ? 27 : 33, color: textColor),
        const SizedBox(height: 3),
        Text(
          AppConfig.appTagline,
          textAlign: TextAlign.center,
          style: th.textTheme.bodySmall?.copyWith(color: subColor),
        ),
      ],
    );
  }
}
