import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'format.dart';
import 'i18n.dart';

/// Chart ranglari tartibi o'zgarmaydi: rang ko'rish buzilishi uchun ham farqlanishi tekshirilgan.
const chartColors = [Color(0xFFB3202A), Color(0xFF2F6FB0), Color(0xFFB8790B)];
const _grid = Color(0xFFEDE3CF);
const _label = TextStyle(fontSize: 11, color: Brand.muted, fontWeight: FontWeight.w500);

String axisText(num n) => compact(n, tr('axis_thousand'), tr('axis_million'));

class ColumnDatum {
  const ColumnDatum(this.label, this.values, {this.title});
  final String label;

  /// Tanlanganda ko'rinadigan to'liq nom.
  final String? title;
  final List<num> values;
  num get total => values.fold(0, (a, b) => a + b);
}

/// Ustunli chart: bitta yoki ustma-ust qatorlar. Ustunga bosib yoki surib aniq qiymat ko'riladi.
class ColumnChart extends StatefulWidget {
  const ColumnChart({super.key, required this.data, this.series = const [], this.height = 200, required this.format, this.colors = chartColors});
  final List<ColumnDatum> data;
  final List<String> series;
  final double height;
  final String Function(num) format;
  final List<Color> colors;
  @override
  State<ColumnChart> createState() => _ColumnChartState();
}

class _ColumnChartState extends State<ColumnChart> with SingleTickerProviderStateMixin {
  int? _selected;
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..forward();
  static const _axis = 58.0;

  @override
  void didUpdateWidget(ColumnChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.data.length) _selected = null;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  int get _best {
    var best = 0;
    for (var i = 1; i < widget.data.length; i++) {
      if (widget.data[i].total > widget.data[best].total) best = i;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data.isEmpty || data.every((d) => d.total == 0)) return SizedBox(height: 90, child: Center(child: Text(tr('chart_empty'), style: const TextStyle(color: Brand.muted))));
    final shown = data[_selected ?? _best];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Tanlangan ustun qiymati: barmoq ostida qolib ketmasligi uchun chart tepasida
      Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${_selected == null ? '${tr('chart_best')}: ' : ''}${shown.title ?? shown.label}', style: const TextStyle(color: Brand.muted, fontWeight: FontWeight.w600)),
        Text(widget.format(shown.total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        if (widget.series.length > 1)
          for (final (i, s) in widget.series.indexed)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: widget.colors[i], borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 6),
              Text('$s ${widget.format(shown.values[i])}', style: const TextStyle(fontSize: 13)),
            ]),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, box) {
        void pick(Offset p) {
          final i = ((p.dx - _axis) / ((box.maxWidth - _axis) / data.length)).floor().clamp(0, data.length - 1);
          if (i != _selected) setState(() => _selected = i);
        }
        return GestureDetector(
          onTapDown: (d) => pick(d.localPosition),
          onHorizontalDragUpdate: (d) => pick(d.localPosition),
          child: AnimatedBuilder(animation: _c, builder: (context, _) => CustomPaint(size: Size(box.maxWidth, widget.height), painter: _Columns(data, widget.colors, _selected, Curves.easeOutCubic.transform(_c.value), _axis))),
        );
      }),
    ]);
  }
}

num _nice(num top) {
  if (top <= 0) return 1;
  final e = pow(10, (log(top) / ln10).floor());
  // Kichik sonlarda 2,5 bo'lmaydi: buyurtma yarimta bo'lmaydi
  for (final m in e > 1 ? [1, 2, 2.5, 4, 5, 10] : [1, 2, 4, 5, 10]) {
    if (top <= m * e) return max(m * e, 1);
  }
  return 10 * e;
}

class _Columns extends CustomPainter {
  _Columns(this.data, this.colors, this.selected, this.t, this.axis);
  final List<ColumnDatum> data;
  final List<Color> colors;
  final int? selected;
  final double t;
  final double axis;

  void _text(Canvas canvas, String s, Offset at, {bool right = false, bool center = false, TextStyle style = _label}) {
    final p = TextPainter(text: TextSpan(text: s, style: style.copyWith(fontFamily: 'packages/baxa_core/Inter')), textDirection: TextDirection.ltr)..layout();
    p.paint(canvas, at + Offset(right ? -p.width : center ? -p.width / 2 : 0, -p.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const bottom = 24.0;
    final h = size.height - bottom - 8, w = size.width - axis;
    final top = _nice(data.map((d) => d.total).reduce(max));
    // Chiziqlar orasi doim yaxlit son: 0, 10, 20… (13, 25, 38 emas)
    final lead = top / pow(10, (log(top) / ln10 + 1e-9).floor());
    final ticks = top < 4 ? top.toInt().clamp(1, 4) : lead == 2 || lead == 4 ? 4 : 5;
    for (var i = 0; i <= ticks; i++) {
      final y = 8 + h - h * i / ticks;
      canvas.drawLine(Offset(axis, y), Offset(size.width, y), Paint()..strokeWidth = 1..color = i == 0 ? const Color(0xFFCDBFB0) : _grid);
      _text(canvas, axisText(top * i / ticks), Offset(axis - 8, y), right: true);
    }
    final slot = w / data.length;
    final bar = min(24.0, max(2.0, slot * .66));
    final every = max(1, (data.length * 34 / w).ceil());
    for (final (i, d) in data.indexed) {
      final x = axis + slot * i + (slot - bar) / 2;
      var y = 8 + h;
      final last = d.values.lastIndexWhere((v) => v > 0);
      for (final (k, v) in d.values.indexed) {
        if (v <= 0) continue;
        final full = h * (v / top) * t;
        final gap = k == last ? 0.0 : 2.0;
        final rect = Rect.fromLTWH(x, y - full + gap, bar, max(0, full - gap));
        final radius = Radius.circular(k == last ? min(4, bar / 2) : 0);
        canvas.drawRRect(RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius), Paint()..color = selected == null || selected == i ? colors[k] : colors[k].withValues(alpha: .38));
        y -= full;
      }
      if (i % every == 0 || i == selected) {
        if (selected != null && i != selected && (i - selected!).abs() < every) continue;
        _text(canvas, d.label, Offset(axis + slot * (i + .5), size.height - 9), center: true, style: i == selected ? _label.copyWith(color: Brand.ink, fontWeight: FontWeight.w800) : _label);
      }
    }
  }

  @override
  bool shouldRepaint(_Columns old) => old.data != data || old.selected != selected || old.t != t;
}

/// Hafta kuni va soat bo'yicha issiqlik xaritasi: bitta rang, ochdan to'qqa.
class HeatGrid extends StatefulWidget {
  const HeatGrid({super.key, required this.cells});

  /// (hafta kuni 0-6, soat 0-23) -> buyurtmalar soni.
  final Map<(int, int), int> cells;
  @override
  State<HeatGrid> createState() => _HeatGridState();
}

class _HeatGridState extends State<HeatGrid> {
  (int, int)? _selected;
  @override
  Widget build(BuildContext context) {
    if (widget.cells.isEmpty) return SizedBox(height: 70, child: Center(child: Text(tr('chart_empty'), style: const TextStyle(color: Brand.muted))));
    final hours = widget.cells.keys.map((k) => k.$2);
    final from = hours.reduce(min), to = hours.reduce(max);
    final top = widget.cells.values.reduce(max);
    final best = widget.cells.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final s = _selected ?? best;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: '${_selected == null ? '${tr('chart_best')}: ' : ''}${tr('day_${s.$1}')} ${pad2(s.$2)}:00  ', style: const TextStyle(color: Brand.muted, fontWeight: FontWeight.w600)),
        TextSpan(text: tr('n_orders', {'n': widget.cells[s] ?? 0}), style: const TextStyle(fontWeight: FontWeight.w800)),
      ])),
      const SizedBox(height: 10),
      for (var d = 0; d < 7; d++)
        Row(children: [
          SizedBox(width: 34, child: Text(tr('day_$d').characters.take(3).toString(), style: _label)),
          for (var h = from; h <= to; h++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _selected = (d, h)),
                child: Container(
                  height: 24, margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: Color.lerp(const Color(0xFFF7EFE0), const Color(0xFF8A0A14), (widget.cells[(d, h)] ?? 0) / top),
                    borderRadius: BorderRadius.circular(4),
                    border: s == (d, h) ? Border.all(color: Brand.ink, width: 1.5) : null,
                  ),
                ),
              ),
            ),
        ]),
      const SizedBox(height: 4),
      Row(children: [
        const SizedBox(width: 34),
        for (var h = from; h <= to; h++) Expanded(child: Text((h - from) % max(1, ((to - from) / 6).ceil()) == 0 ? '$h' : '', textAlign: TextAlign.center, style: _label)),
      ]),
    ]);
  }
}

/// Nomi, qiymati va uzunligi bilan gorizontal ustunlar.
class RankBars extends StatelessWidget {
  const RankBars({super.key, required this.rows, required this.format, this.color});
  final List<({String name, String? note, num value})> rows;
  final String Function(num) format;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final top = rows.isEmpty ? 1 : rows.map((r) => r.value).reduce(max);
    return Column(children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
              if (r.note != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(r.note!, style: const TextStyle(color: Brand.muted, fontSize: 13))),
              Text(format(r.value), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            ]),
            const SizedBox(height: 5),
            LayoutBuilder(
              builder: (context, box) => TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: top == 0 ? 0 : r.value / top),
                duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic,
                builder: (context, v, _) => Container(height: 8, width: max(2, box.maxWidth * v), decoration: BoxDecoration(color: color ?? chartColors[0], borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// Bitta ko'rsatkich va oldingi davrga nisbatan o'zgarishi.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.now, this.before, this.upIsGood = true, this.icon});
  final String label;
  final String value;
  final num? now;
  final num? before;
  final bool upIsGood;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: Brand.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            if (icon != null) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(icon, size: 16, color: Brand.muted)),
            Expanded(child: Text(label, maxLines: 2, style: const TextStyle(color: Brand.muted, fontSize: 12.5, height: 1.2))),
          ]),
          const SizedBox(height: 8),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
          if (now != null) Padding(padding: const EdgeInsets.only(top: 4), child: DeltaText(now: now!, before: before ?? 0, upIsGood: upIsGood)),
        ]),
      );
}

class DeltaText extends StatelessWidget {
  const DeltaText({super.key, required this.now, required this.before, this.upIsGood = true, this.light = false});
  final num now;
  final num before;
  final bool upIsGood;
  final bool light;
  @override
  Widget build(BuildContext context) {
    if (before == 0) return Text(now == 0 ? '–' : tr('delta_new'), style: TextStyle(fontSize: 12, color: light ? Brand.cream.withValues(alpha: .7) : Brand.muted));
    final pct = ((now - before) / before * 100).round();
    final good = pct == 0 || (pct > 0) == upIsGood;
    final color = light ? Brand.cream : pct == 0 ? Brand.muted : good ? Brand.green : Brand.red;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(pct == 0 ? Icons.remove_rounded : pct > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14, color: color),
      const SizedBox(width: 2),
      Text('${pct.abs()}%', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
    ]);
  }
}
