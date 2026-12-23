import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'format.dart';

/// Bosilganda yengil siqiladigan element.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap, this.scale = .97, this.label});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final String? label;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) => mounted ? setState(() => _down = v) : null;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true, enabled: widget.onTap != null, label: widget.label, onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null ? null : (_) => _set(true),
          onTapCancel: () => _set(false),
          onTapUp: (_) => _set(false),
          onTap: widget.onTap == null ? null : () { unawaited(HapticFeedback.selectionClick()); widget.onTap!(); },
          child: AnimatedScale(scale: _down ? widget.scale : 1, duration: const Duration(milliseconds: 130), curve: Curves.easeOut, child: widget.child),
        ),
      );
}

/// Ro'yxat elementlari birin-ketin yumshoq chiqadi. Tizimda animatsiya o'chirilgan bo'lsa, darhol ko'rinadi.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;
  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  Timer? _timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value > 0 || _timer != null) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _timer = Timer(Duration(milliseconds: 45 * widget.index.clamp(0, 8)), _c.forward);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(a), child: widget.child));
  }
}

/// Summa o'zgarganda raqamlar silliq sanaladi.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.style, this.format, this.duration = const Duration(milliseconds: 500), this.align});
  final num value;
  final TextStyle style;
  final String Function(num)? format;
  final Duration duration;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration,
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Text((format ?? digits)(v), textAlign: align, style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      );
}

class Shimmer extends StatefulWidget {
  const Shimmer({super.key, this.width, this.height, this.radius = 16});
  final double? width;
  final double? height;
  final double radius;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Container(
          width: widget.width, height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(begin: Alignment(-2 + 4 * _c.value, 0), end: Alignment(-1 + 4 * _c.value, .3), colors: const [Color(0xFFF1E8D6), Color(0xFFFBF6EA), Color(0xFFF1E8D6)]),
          ),
        ),
      );
}

/// Bosib tanlanadigan yoki faqat ko'rsatiladigan yulduzchalar.
class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.onChanged, this.size = 18});
  final num value;
  final void Function(int)? onChanged;
  final double size;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          onChanged == null
              ? Icon(i <= value.round() ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: Brand.gold)
              : IconButton(
                  tooltip: '$i', padding: const EdgeInsets.all(4), constraints: const BoxConstraints(),
                  onPressed: () { unawaited(HapticFeedback.selectionClick()); onChanged!(i); },
                  icon: AnimatedScale(scale: i <= value ? 1.08 : 1, duration: const Duration(milliseconds: 160), child: Icon(i <= value ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: Brand.gold)),
                ),
      ]);
}
