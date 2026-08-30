/// The two charts on the home screen.
///
/// Both are hand-painted rather than pulled from a charting package: the app
/// ships offline-first and a chart library would add a dependency, a licence and
/// a megabyte for two figures. What is here is deliberately small — a bar chart
/// with a running-total curve, and a set of concentric gauges.
///
/// Every number they draw comes from data the user actually entered. Where a
/// metric has no denominator yet — no contract value, no budget — the ring is
/// drawn empty and the legend says why instead of showing a flattering zero.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

// ---------------------------------------------------------------------------
// shared
// ---------------------------------------------------------------------------

/// Staggered progress for item [i] of [n] at overall time [t].
///
/// Each item animates over [window] of the timeline, and the start of its window
/// is spread across the rest, so the chart draws itself left to right instead of
/// snapping in all at once.
double _stagger(int i, int n, double t, {double window = .55}) {
  if (n <= 1) return t.clamp(0.0, 1.0).toDouble();
  final start = (1 - window) * (i / (n - 1));
  return ((t - start) / window).clamp(0.0, 1.0).toDouble();
}

// ===========================================================================
// 1. daily spend + running total
// ===========================================================================

/// One column of the spend chart.
class _Bar {
  final int dateKey;
  final int paise;
  final int runningPaise;
  const _Bar(this.dateKey, this.paise, this.runningPaise);
}

/// Money leaving the business, day by day, with the running total across the
/// window drawn over it.
///
/// The two series are on different scales — a single day against a fortnight's
/// total — so each gets its own labelled maximum. Reading the curve against the
/// bars' scale would be wrong, and the labels are there to stop that.
class SpendTrendChart extends StatefulWidget {
  /// Days that had spend, as returned by `AppState.spendSeries`. Missing days
  /// are filled in as zero so the columns line up with the calendar.
  final List<({int date, int paise})> series;

  /// Width of the window in days. Must match the query that built [series].
  final int days;

  final double height;

  const SpendTrendChart({
    super.key,
    required this.series,
    this.days = 14,
    this.height = 128,
  });

  @override
  State<SpendTrendChart> createState() => _SpendTrendChartState();
}

class _SpendTrendChartState extends State<SpendTrendChart> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    duration: const Duration(milliseconds: 900),
    vsync: this,
  );
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  List<_Bar> _bars = const [];
  int? _sel;

  @override
  void initState() {
    super.initState();
    _fill();
    _c.forward();
  }

  @override
  void didUpdateWidget(SpendTrendChart old) {
    super.didUpdateWidget(old);
    if (old.days != widget.days || !_sameSeries(old.series, widget.series)) {
      _fill();
      // Replaying the grow animation is the point: money moved, and the chart
      // should visibly redraw rather than silently swap numbers.
      _c.forward(from: 0);
    }
  }

  static bool _sameSeries(List<({int date, int paise})> a, List<({int date, int paise})> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].date != b[i].date || a[i].paise != b[i].paise) return false;
    }
    return true;
  }

  void _fill() {
    final byDate = <int, int>{for (final e in widget.series) e.date: e.paise};
    final now = DateTime.now();
    final out = <_Bar>[];
    var running = 0;
    // Counting down to today keeps the newest column on the right. Building the
    // date with day arithmetic rather than subtracting a Duration avoids the
    // hour-shift a daylight-saving boundary would introduce.
    for (var i = widget.days - 1; i >= 0; i--) {
      final key = dayKey(DateTime(now.year, now.month, now.day - i));
      final v = byDate[key] ?? 0;
      running += v;
      out.add(_Bar(key, v, running));
    }
    _bars = out;
    if (_sel != null && _sel! >= out.length) _sel = null;
  }

  void _pick(double dx, double width) {
    if (_bars.isEmpty || width <= 0) return;
    final i = (dx / width * _bars.length).floor().clamp(0, _bars.length - 1);
    if (i != _sel) setState(() => _sel = i);
  }

  void _clear() {
    if (_sel != null) setState(() => _sel = null);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final dark = th.brightness == Brightness.dark;

    final total = _bars.isEmpty ? 0 : _bars.last.runningPaise;
    var maxDaily = 0;
    for (final b in _bars) {
      if (b.paise > maxDaily) maxDaily = b.paise;
    }
    final sel = _sel == null ? null : _bars[_sel!];
    final busiest = maxDaily == 0 ? null : _bars.firstWhere((b) => b.paise == maxDaily);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- heading, which doubles as the readout ----
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sel == null ? 'Daily spend' : Fmt.date(sel.dateKey),
                    style: th.textTheme.titleSmall,
                  ),
                  Text(
                    sel == null
                        ? 'Last ${widget.days} days • ${Fmt.moneyShort(total)} in total'
                        : '${Fmt.moneyShort(sel.paise)} that day • ${Fmt.moneyShort(sel.runningPaise)} by then',
                    style: th.textTheme.bodySmall,
                    // The two keys to the right leave this about 30 px short of
                    // its natural width on a phone, so a single line clipped the
                    // total to "₹3.13 L in tot…". The heading Row is top-aligned,
                    // so a second line grows downward and disturbs nothing.
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Gap.s,
            _Key(color: AppColor.primary, label: 'Per day'),
            Gap.s,
            _Key(color: AppColor.info, label: 'Running'),
          ],
        ),
        Gap.s,

        // ---- the plot ----
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) {
              final chart = AnimatedBuilder(
                animation: _t,
                builder: (context, _) => CustomPaint(
                  painter: _SpendPainter(
                    bars: _bars,
                    t: MediaQuery.disableAnimationsOf(context) ? 1 : _t.value,
                    maxDaily: maxDaily,
                    maxRunning: total,
                    selected: _sel,
                    bar: AppColor.primary,
                    line: AppColor.info,
                    grid: th.dividerColor,
                    dark: dark,
                  ),
                  size: Size(box.maxWidth, widget.height),
                ),
              );
              // Both pointers get the same readout: hovering with a mouse on a
              // desktop and dragging a finger across the bars on a phone.
              return MouseRegion(
                onHover: (e) => _pick(e.localPosition.dx, box.maxWidth),
                onExit: (_) => _clear(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => _pick(e.localPosition.dx, box.maxWidth),
                  onHorizontalDragUpdate: (e) => _pick(e.localPosition.dx, box.maxWidth),
                  onHorizontalDragEnd: (_) => _clear(),
                  child: chart,
                ),
              );
            },
          ),
        ),

        // ---- the window, and the peak inside it ----
        //
        // The middle label takes what is left between the two dates rather than
        // sitting between a pair of Spacers: at its natural width on a phone it
        // overflowed the row by about 30 px, and a Spacer cannot shrink a sibling.
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Text(_bars.isEmpty ? '' : Fmt.dateShort(_bars.first.dateKey), style: th.textTheme.labelSmall),
              Expanded(
                child: maxDaily == 0
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          'Busiest ${Fmt.dateShort(busiest!.dateKey)} • ${Fmt.moneyShort(maxDaily)}',
                          style: th.textTheme.labelSmall,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ),
              Text('Today', style: th.textTheme.labelSmall),
            ],
          ),
        ),
        if (maxDaily == 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Nothing recorded in the last ${widget.days} days. Add a day on any site and it appears here.',
              style: th.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  final Color color;
  final String label;
  const _Key({required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}

class _SpendPainter extends CustomPainter {
  final List<_Bar> bars;
  final double t;
  final int maxDaily;
  final int maxRunning;
  final int? selected;
  final Color bar;
  final Color line;
  final Color grid;
  final bool dark;

  const _SpendPainter({
    required this.bars,
    required this.t,
    required this.maxDaily,
    required this.maxRunning,
    required this.selected,
    required this.bar,
    required this.line,
    required this.grid,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    const top = 6.0;
    final base = size.height - 1;
    final plot = base - top;
    final slot = size.width / bars.length;
    final barW = math.min(18.0, math.max(3.0, slot * .52));

    // baseline
    canvas.drawLine(
      Offset(0, base),
      Offset(size.width, base),
      Paint()..color = grid..strokeWidth = 1,
    );

    double cx(int i) => slot * i + slot / 2;

    // ---- running total, as an area under a curve ----
    if (maxRunning > 0 && bars.length > 1) {
      double ry(int v) => base - plot * (v / maxRunning) * .92;
      final shown = 1 + (t * (bars.length - 1));
      final whole = shown.floor().clamp(1, bars.length - 1);
      final pts = <Offset>[for (var i = 0; i <= whole; i++) Offset(cx(i), ry(bars[i].runningPaise))];
      // Partial last segment, so the curve grows smoothly rather than in steps.
      final frac = shown - whole;
      if (frac > 0 && whole + 1 < bars.length) {
        final a = pts.last;
        final b = Offset(cx(whole + 1), ry(bars[whole + 1].runningPaise));
        pts.add(Offset(a.dx + (b.dx - a.dx) * frac, a.dy + (b.dy - a.dy) * frac));
      }
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      final fill = Path.from(path)
        ..lineTo(pts.last.dx, base)
        ..lineTo(pts.first.dx, base)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [line.withValues(alpha: dark ? .30 : .18), line.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(0, top, size.width, plot)),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawCircle(pts.last, 3, Paint()..color = line);
    }

    // ---- one bar per day ----
    for (var i = 0; i < bars.length; i++) {
      final v = bars[i].paise;
      final isSel = selected == i;
      if (v <= 0 || maxDaily <= 0) {
        // An empty day still gets a mark, so a gap reads as "nothing spent"
        // rather than as a column that failed to draw.
        canvas.drawCircle(Offset(cx(i), base - 2), 1.4, Paint()..color = grid);
        continue;
      }
      final h = plot * (v / maxDaily) * .92 * _stagger(i, bars.length, t);
      if (h <= 0.5) continue;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(cx(i) - barW / 2, base - h, barW, h),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = isSel ? bar : bar.withValues(alpha: dark ? .78 : .85),
      );
    }

    // ---- selection guide ----
    if (selected != null) {
      final x = cx(selected!);
      canvas.drawLine(
        Offset(x, top - 4),
        Offset(x, base),
        Paint()
          ..color = bar.withValues(alpha: .45)
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpendPainter old) =>
      old.t != t ||
      old.selected != selected ||
      old.maxDaily != maxDaily ||
      old.maxRunning != maxRunning ||
      old.bars != bars ||
      old.dark != dark;
}

// ===========================================================================
// 2. concentric gauges
// ===========================================================================

/// One ring: a percentage, what it means, and the numbers behind it.
class RingMetric {
  final String label;

  /// 0–100 normally; more than 100 is allowed and reported honestly in the
  /// legend while the arc itself stops at full.
  final double percent;

  final Color color;

  /// The raw figures, e.g. "₹4.2L of ₹9L". Shown under the label.
  final String detail;

  /// False when the metric has no denominator yet. The ring is left empty and
  /// the legend shows a dash — better than a 0% that looks like bad news.
  final bool hasData;

  const RingMetric({
    required this.label,
    required this.percent,
    required this.color,
    this.detail = '',
    this.hasData = true,
  });

  double get arc => hasData ? percent.clamp(0, 100).toDouble() : 0;
  String get reading => hasData ? Fmt.pct(percent) : '—';
}

/// Three or four metrics as concentric arcs, outermost first.
/// How a stack of [rings] rings divides up a box [size] wide.
///
/// The painter needs this to draw them; the widget needs it to know how much
/// room is left in the middle. Working it out twice is how a headline ends up
/// printed on top of the innermost ring.
({double stroke, double gap, double outer, double hole}) _ringGeometry(double size, int rings) {
  final n = math.max(1, rings);
  // Thin enough that four rings still leave a hole worth writing in, thick
  // enough that each colour reads at a glance.
  final stroke = math.max(5.0, size / (n * 4.8));
  final gap = stroke * .5;
  final outer = size / 2 - stroke / 2;
  final inner = outer - (n - 1) * (stroke + gap);
  return (stroke: stroke, gap: gap, outer: outer, hole: math.max(0, inner - stroke / 2));
}

class MultiRingChart extends StatefulWidget {
  final List<RingMetric> metrics;
  final double size;

  /// Drawn in the hole. Usually the headline number. Scaled down if it does not
  /// fit, so it can never spill over the rings.
  final Widget? centre;

  const MultiRingChart({
    super.key,
    required this.metrics,
    this.size = 150,
    this.centre,
  });

  /// Radius of the empty middle once [rings] rings have taken their share of a
  /// box [size] wide.
  static double holeRadius(double size, int rings) => _ringGeometry(size, rings).hole;

  @override
  State<MultiRingChart> createState() => _MultiRingChartState();
}

class _MultiRingChartState extends State<MultiRingChart> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    duration: const Duration(milliseconds: 1100),
    vsync: this,
  );
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void didUpdateWidget(MultiRingChart old) {
    super.didUpdateWidget(old);
    final was = old.metrics.map((m) => '${m.percent}|${m.hasData}').join(',');
    final now = widget.metrics.map((m) => '${m.percent}|${m.hasData}').join(',');
    if (was != now) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, child) => CustomPaint(
          painter: _RingPainter(metrics: widget.metrics, t: still ? 1 : _t.value),
          child: child,
        ),
        // The centre belongs to the hole, not to the whole box. The largest
        // square that fits inside a circle of radius r has side r√2.
        child: widget.centre == null
            ? null
            : Center(
                child: SizedBox.square(
                  dimension: MultiRingChart.holeRadius(widget.size, widget.metrics.length) * math.sqrt2,
                  child: FittedBox(fit: BoxFit.scaleDown, child: widget.centre),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final List<RingMetric> metrics;
  final double t;

  const _RingPainter({required this.metrics, required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    if (metrics.isEmpty) return;
    final centre = size.center(Offset.zero);
    final n = metrics.length;
    // Rings share the radius between them, with a gap so neighbouring colours
    // never touch. Same arithmetic the centre label is sized from.
    final g = _ringGeometry(size.width, n);
    final stroke = g.stroke;
    final gap = g.gap;
    var radius = g.outer;

    for (var i = 0; i < n; i++) {
      final m = metrics[i];
      final rect = Rect.fromCircle(center: centre, radius: radius);
      final track = Paint()
        ..color = m.color.withValues(alpha: .14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke;
      canvas.drawCircle(centre, radius, track);

      final sweep = m.arc / 100 * 2 * math.pi * _stagger(i, n, t, window: .7);
      if (sweep > 0.001) {
        canvas.drawArc(
          rect,
          -math.pi / 2,
          sweep,
          false,
          Paint()
            ..color = m.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round,
        );
      }
      radius -= stroke + gap;
      if (radius <= stroke) break;
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.t != t || old.metrics != metrics;
}

/// The key to a [MultiRingChart]. Kept separate so the caller decides whether it
/// sits beside the rings or under them.
class RingLegend extends StatelessWidget {
  final List<RingMetric> metrics;
  const RingLegend({super.key, required this.metrics});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in metrics)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: m.hasData ? m.color : m.color.withValues(alpha: .3),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                Gap.s,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Two lines, not one: the reading beside it is wide enough
                      // that a label as ordinary as "Payment received" ellipsised
                      // to "Payment rece…" on a phone. Wrapping costs a row of
                      // height; a clipped word costs the meaning.
                      Text(m.label, style: th.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                      if (m.detail.isNotEmpty)
                        Text(m.detail, style: th.textTheme.labelSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Gap.s,
                Text(
                  m.reading,
                  // The swatch above keeps the ring's own colour; the reading is
                  // 14px text and takes the readable counterpart of it.
                  style: th.textTheme.titleSmall
                      ?.copyWith(color: m.hasData ? Tint.inkOf(context, m.color) : Tint.faint(context)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
