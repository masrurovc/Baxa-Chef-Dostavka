import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'brand.dart';

/// Spidometr yoyi. Chegaradan oshganda rang va yozuv birga o'zgaradi.
class Speedometer extends StatelessWidget {
  const Speedometer({super.key, required this.speed, required this.limit, this.size = 128, this.dark = true});
  final int speed;
  final int limit;
  final double size;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final over = speed > limit;
    final text = dark ? Brand.cream : Brand.ink;
    return Semantics(
      label: '$speed km/soat',
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: speed.toDouble()),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _Arc(v, limit, over, text),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('${v.round()}', style: TextStyle(fontSize: size * .32, height: 1, fontWeight: FontWeight.w800, color: over ? const Color(0xFFFF6B5E) : text, fontFeatures: const [FontFeature.tabularFigures()])),
              Text('km/h', style: TextStyle(fontSize: size * .1, color: text.withValues(alpha: .7), fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Arc extends CustomPainter {
  _Arc(this.speed, this.limit, this.over, this.text);
  final double speed;
  final int limit;
  final bool over;
  final Color text;
  @override
  void paint(Canvas canvas, Size size) {
    const start = pi * .78, sweep = pi * 1.44;
    final w = size.width * .075;
    final rect = Rect.fromLTWH(w, w, size.width - 2 * w, size.height - 2 * w);
    final top = max(120, limit + 40);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, start, sweep, false, p..color = text.withValues(alpha: .16));
    if (speed > .5) canvas.drawArc(rect, start, sweep * (speed / top).clamp(0, 1), false, p..color = over ? const Color(0xFFFF6B5E) : const Color(0xFF6FD08C));
    // Chegara belgisi
    final a = start + sweep * limit / top;
    final c = size.center(Offset.zero), r = rect.width / 2;
    canvas.drawLine(c + Offset(cos(a), sin(a)) * (r - w * .9), c + Offset(cos(a), sin(a)) * (r + w * .9), Paint()..strokeWidth = 3..color = text);
  }

  @override
  bool shouldRepaint(_Arc old) => old.speed != speed || old.over != over || old.limit != limit;
}
