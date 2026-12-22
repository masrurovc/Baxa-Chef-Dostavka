import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand.dart';

export 'package:flutter_map/flutter_map.dart' show MapController, Marker, MapOptions, CameraFit;
export 'package:latlong2/latlong.dart' show LatLng;

/// OpenStreetMap xaritasi. Bo'laklar o'z serverimizdagi keshdan olinadi.
class BaxaMap extends StatelessWidget {
  const BaxaMap({super.key, required this.center, this.zoom = 14, this.markers = const [], this.fit = const [], this.controller, this.onMove, this.interactive = true});
  final LatLng center;
  final double zoom;
  final List<Marker> markers;

  /// Berilsa, xarita shu nuqtalarning hammasini sig'diradi.
  final List<LatLng> fit;
  final MapController? controller;
  final void Function(LatLng center, bool byUser)? onMove;
  final bool interactive;

  @override
  Widget build(BuildContext context) => FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center,
          initialZoom: zoom,
          minZoom: 5,
          maxZoom: 19,
          initialCameraFit: fit.length < 2 ? null : CameraFit.coordinates(coordinates: fit, padding: const EdgeInsets.all(48), maxZoom: 16),
          interactionOptions: InteractionOptions(flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none),
          onPositionChanged: (camera, byUser) => onMove?.call(camera.center, byUser),
        ),
        children: [
          TileLayer(urlTemplate: '$apiUrl/tiles/{z}/{x}/{y}.png', userAgentPackageName: 'uz.baxachef', maxNativeZoom: 19),
          MarkerLayer(markers: markers),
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
