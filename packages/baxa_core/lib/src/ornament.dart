import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'brand.dart';

/// O'zbek lagani: rasmsiz taomlar uchun ham, bezak uchun ham. Naqsh `seed` ga qarab o'zgaradi.
class PlateArt extends StatelessWidget {
  const PlateArt({super.key, required this.seed, this.width, this.height, this.background = true});
  final int seed;
  final double? width;
  final double? height;
  final bool background;
  @override
  Widget build(BuildContext context) => SizedBox(width: width, height: height, child: CustomPaint(painter: _PlatePainter(seed, background), size: Size.infinite, isComplex: true));
}

class _PlatePainter extends CustomPainter {
  _PlatePainter(this.seed, this.background);
  final int seed;
  final bool background;

  static const _palettes = [
    (Color(0xFFF4E3C1), Color(0xFF990611), Color(0xFF3F0000), Color(0xFFD9A441)),
    (Color(0xFFF6E6CF), Color(0xFFB4532A), Color(0xFF5A1E0E), Color(0xFFE2B04A)),
    (Color(0xFFEFE7D3), Color(0xFF1F5E66), Color(0xFF123A40), Color(0xFFC98A3C)),
    (Color(0xFFF5E4D4), Color(0xFF7D1D3F), Color(0xFF3E0C1E), Color(0xFFDB9A4C)),
    (Color(0xFFEDE8CF), Color(0xFF5B6B2C), Color(0xFF2F3A14), Color(0xFFD8A13E)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final (bg, main, deep, gold) = _palettes[seed % _palettes.length];
    final c = size.center(Offset.zero);
    if (background) {
      canvas.drawRect(Offset.zero & size, Paint()..shader = RadialGradient(colors: [Color.lerp(bg, Colors.white, .55)!, bg], radius: .9).createShader(Offset.zero & size));
    }
    final r = min(size.width, size.height) * .43;
    if (r < 6) return;
    canvas.drawCircle(c + Offset(0, r * .07), r * 1.01, Paint()..color = const Color(0x33401A10)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .09));
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFFBF1));
    canvas.drawCircle(c, r * .965, Paint()..style = PaintingStyle.stroke..strokeWidth = r * .035..color = main);
    final petals = [16, 20, 24][(seed ~/ 5) % 3];
    // Tashqi gulbarglar
    for (var i = 0; i < petals; i++) {
      final a = 2 * pi * i / petals;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(a);
      final leaf = Path()..moveTo(0, -r * .92)..quadraticBezierTo(r * .085, -r * .80, 0, -r * .66)..quadraticBezierTo(-r * .085, -r * .80, 0, -r * .92);
      canvas.drawPath(leaf, Paint()..color = i.isEven ? main : gold);
      if (r > 34) canvas.drawCircle(Offset(0, -r * .60), r * .017, Paint()..color = deep);
      canvas.restore();
    }
    canvas.drawCircle(c, r * .56, Paint()..style = PaintingStyle.stroke..strokeWidth = r * .022..color = deep);
    canvas.drawCircle(c, r * .52, Paint()..style = PaintingStyle.stroke..strokeWidth = r * .012..color = gold);
    // Markazdagi gul
    final inner = 8 + (seed % 3) * 2;
    for (var ring = 0; ring < 2; ring++) {
      final len = r * (ring == 0 ? .44 : .27);
      for (var i = 0; i < inner; i++) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(2 * pi * i / inner + ring * pi / inner);
        final leaf = Path()..moveTo(0, 0)..cubicTo(len * .34, -len * .35, len * .2, -len * .85, 0, -len)..cubicTo(-len * .2, -len * .85, -len * .34, -len * .35, 0, 0);
        canvas.drawPath(leaf, Paint()..color = ring == 0 ? main.withValues(alpha: .92) : gold);
        canvas.restore();
      }
    }
    canvas.drawCircle(c, r * .085, Paint()..color = deep);
    canvas.drawCircle(c, r * .04, Paint()..color = const Color(0xFFFFFBF1));
  }

  @override
  bool shouldRepaint(_PlatePainter old) => old.seed != seed;
}

/// To'q sarlavhalar ortidagi so'zana naqshi: juda och, yozuvga xalaqit bermaydi.
class SuzaniBackground extends StatelessWidget {
  const SuzaniBackground({super.key, this.child, this.color = Brand.maroon, this.radius = BorderRadius.zero});
  final Widget? child;
  final Color color;
  final BorderRadius radius;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: radius, child: CustomPaint(painter: _SuzaniPainter(color), child: child));
}

class _SuzaniPainter extends CustomPainter {
  _SuzaniPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Brand.red, .38)!, color, Color.lerp(color, Colors.black, .28)!]).createShader(Offset.zero & size));
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    void flower(Offset c, double r, double alpha) {
      final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = Brand.cream.withValues(alpha: alpha);
      for (final k in [1.0, .72, .3]) {
        canvas.drawCircle(c, r * k, paint);
      }
      for (var i = 0; i < 16; i++) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(2 * pi * i / 16);
        canvas.drawPath(Path()..moveTo(0, -r * .3)..cubicTo(r * .13, -r * .45, r * .08, -r * .62, 0, -r * .72)..cubicTo(-r * .08, -r * .62, -r * .13, -r * .45, 0, -r * .3), paint);
        canvas.drawPath(Path()..moveTo(0, -r * .74)..quadraticBezierTo(r * .09, -r * .86, 0, -r * .98)..quadraticBezierTo(-r * .09, -r * .86, 0, -r * .74), paint);
        canvas.restore();
      }
    }
    flower(Offset(size.width * .95, size.height * .18), 118, .17);
    flower(Offset(size.width * .04, size.height * 1.02), 86, .12);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SuzaniPainter old) => old.color != color;
}
