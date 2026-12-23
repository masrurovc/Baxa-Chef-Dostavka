import 'dart:async';
import 'dart:math';

import 'package:baxa_core/baxa_core.dart';
import 'package:flutter/services.dart';

/// Savat belgisi: uchib kelgan taom shu yerga tushadi.
final cartTarget = GlobalKey();

/// Har qo'nishda oshadi, savat belgisi shunga qarab sakraydi.
final cartBump = ValueNotifier(0);

/// Taom rasmi yoy bo'ylab aylanib uchib, savatga tushadi.
void flyToCart(BuildContext from, MenuItem item) {
  final box = from.findRenderObject() as RenderBox?;
  final target = cartTarget.currentContext?.findRenderObject() as RenderBox?;
  final overlay = Navigator.of(from, rootNavigator: true).overlay;
  if (box == null || !box.hasSize || target == null || !target.attached || overlay == null || MediaQuery.disableAnimationsOf(from)) {
    cartBump.value++;
    return;
  }
  final start = box.localToGlobal(box.size.center(Offset.zero));
  final end = target.localToGlobal(target.size.center(Offset.zero));
  final size = min(box.size.shortestSide, 150.0).clamp(56.0, 150.0);
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _Flight(item: item, start: start, end: end, size: size, onDone: () {
        entry.remove();
        cartBump.value++;
        unawaited(HapticFeedback.mediumImpact());
      }));
  overlay.insert(entry);
}

class _Flight extends StatefulWidget {
  const _Flight({required this.item, required this.start, required this.end, required this.size, required this.onDone});
  final MenuItem item;
  final Offset start;
  final Offset end;
  final double size;
  final VoidCallback onDone;
  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  @override
  void initState() {
    super.initState();
    unawaited(_c.forward().then((_) => widget.onDone()));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          child: DecoratedBox(
            decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x44000000), blurRadius: 18, offset: Offset(0, 8))]),
            child: ClipOval(child: FoodImage(widget.item.image, width: widget.size, height: widget.size, radius: 0, seed: widget.item.id)),
          ),
          builder: (context, child) {
            final t = Curves.easeInOutCubic.transform(_c.value);
            final control = Offset((widget.start.dx + widget.end.dx) / 2 + (widget.end.dx - widget.start.dx) * .15, min(widget.start.dy, widget.end.dy) - 120);
            final p = widget.start * pow(1 - t, 2).toDouble() + control * (2 * (1 - t) * t) + widget.end * (t * t);
            // Avval biroz kattalashib «ko'tariladi», keyin kichrayib savatga kiradi
            final scale = t < .18 ? 1 + t * .7 : 1.126 - (t - .18) / .82 * .95;
            return Stack(children: [
              Positioned(left: p.dx - widget.size / 2, top: p.dy - widget.size / 2, child: Opacity(opacity: t > .94 ? (1 - t) / .06 : 1, child: Transform.rotate(angle: t * 1.1, child: Transform.scale(scale: scale, child: child)))),
            ]);
          },
        ),
      );
}
