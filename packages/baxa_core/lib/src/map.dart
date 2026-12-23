import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand.dart';

export 'package:flutter_map/flutter_map.dart' show MapController, Marker, MapOptions, CameraFit, MapCamera;
export 'package:latlong2/latlong.dart' show LatLng;

/// OpenStreetMap xaritasi. Bo'laklar o'z serverimizdagi keshdan olinadi.
class BaxaMap extends StatelessWidget {
  const BaxaMap({super.key, required this.center, this.zoom = 14, this.markers = const [], this.fit = const [], this.controller, this.onMove, this.interactive = true, this.route = const [], this.car, this.cars = const [], this.carColor = Brand.red, this.trail = const [], this.minimal = false, this.rotate = false, this.onReady, this.fitPadding = const EdgeInsets.all(52)});
  final LatLng center;
  final double zoom;
  final List<Marker> markers;

  /// Berilsa, xarita shu nuqtalarning hammasini sig'diradi.
  final List<LatLng> fit;
  final MapController? controller;
  final void Function(LatLng center, bool byUser)? onMove;
  final bool interactive;

  /// Borish kerak bo'lgan yo'l va bosib o'tilgan iz.
  final List<LatLng> route;
  final List<LatLng> trail;

  /// Jonli kuryer: yangi nuqta kelganda sakramasdan silliq siljiydi.
  final LatLng? car;
  final List<Widget> cars;
  final Color carColor;
  final bool minimal;
  final VoidCallback? onReady;

  /// Ustida varaq yoki tugma turgan xaritada belgilar uning ostida qolmasligi uchun.
  final EdgeInsets fitPadding;
  final bool rotate;

  @override
  Widget build(BuildContext context) => FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center,
          initialZoom: zoom,
          minZoom: 5,
          maxZoom: 19,
          initialCameraFit: fit.length < 2 ? null : CameraFit.coordinates(coordinates: fit, padding: fitPadding, maxZoom: 16),
          interactionOptions: InteractionOptions(flags: interactive ? (rotate ? InteractiveFlag.all : InteractiveFlag.all & ~InteractiveFlag.rotate) : InteractiveFlag.none),
          onMapReady: onReady,
          onPositionChanged: (camera, byUser) => onMove?.call(camera.center, byUser),
        ),
        children: [
          // Xarita ranglari biroz tindirilgan: yo'l chizig'i va belgilar ajralib turadi
          ColorFiltered(
            colorFilter: const ColorFilter.matrix([.62, .32, .06, 0, 14, .20, .72, .08, 0, 10, .18, .30, .46, 0, 2, 0, 0, 0, 1, 0]),
            child: TileLayer(urlTemplate: '$apiUrl/tiles/{z}/{x}/{y}.png', userAgentPackageName: 'uz.baxachef', maxNativeZoom: 19),
          ),
          if (trail.length > 1) PolylineLayer(polylines: [Polyline(points: trail, strokeWidth: 5, color: Brand.muted.withValues(alpha: .55))]),
          if (route.length > 1) PolylineLayer(polylines: [Polyline(points: route, strokeWidth: 6, color: Brand.red, borderStrokeWidth: 2.5, borderColor: Colors.white)]),
          MarkerLayer(markers: markers),
          ...cars,
          if (car != null) LiveCar(at: car!, color: carColor),
          Align(
            alignment: Alignment.bottomRight,
            child: Container(
              color: Colors.white70,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: const Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Brand.ink)),
            ),
          ),
        ],
      );
}

Marker pin(LatLng at, IconData icon, Color color) => Marker(
      // Navigator xaritani bursa ham belgi tik turadi
      rotate: true,
      point: at,
      width: 44,
      height: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );

class LiveCar extends StatefulWidget {
  const LiveCar({super.key, required this.at, this.color = Brand.red, this.duration = const Duration(milliseconds: 2600), this.icon = Icons.delivery_dining_rounded, this.label});
  final LatLng at;
  final Color color;
  final Duration duration;
  final IconData icon;
  final String? label;
  @override
  State<LiveCar> createState() => _LiveCarState();
}

class _LiveCarState extends State<LiveCar> with TickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: widget.duration, value: 1);
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
  late LatLng _from = widget.at;
  late LatLng _to = widget.at;

  LatLng get _now => LatLng(_from.latitude + (_to.latitude - _from.latitude) * _move.value, _from.longitude + (_to.longitude - _from.longitude) * _move.value);

  @override
  void didUpdateWidget(LiveCar old) {
    super.didUpdateWidget(old);
    if (widget.at == _to) return;
    _from = _now;
    _to = widget.at;
    _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([_move, _pulse]),
        builder: (context, _) => MarkerLayer(markers: [
          Marker(
            point: _now, width: 84, height: 84,
            child: Stack(alignment: Alignment.center, children: [
              Container(width: 40 + 40 * _pulse.value, height: 40 + 40 * _pulse.value, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: .28 * (1 - _pulse.value)))),
              Container(
                width: 46, height: 46,
                decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 3))]),
                child: Icon(widget.icon, color: Colors.white, size: 24),
              ),
              if (widget.label != null) Positioned(bottom: 0, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: Brand.ink, borderRadius: BorderRadius.circular(8)), child: Text(widget.label!, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)))),
            ]),
          ),
        ]),
      );
}
