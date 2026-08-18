import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class MapProvider extends ChangeNotifier {
  /// Default center is a sane world location (0,0 is ocean). Use Nairobi CBD as fallback.
  LatLng _center = const LatLng(-1.286389, 36.817223);
  double _zoom = 12;

  LatLng get center => _center;
  double get zoom => _zoom;

  Future<void> loadMapState() async {
    // No persistence implemented yet; placeholder for future storage.
    return;
  }

  void setMapState(double zoom, LatLng center) {
    _zoom = zoom;
    _center = center;
    notifyListeners();
  }
}
