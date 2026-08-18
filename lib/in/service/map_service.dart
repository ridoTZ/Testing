import 'dart:convert';

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

/// Google Maps / Places helper service
/// - Directions API for route + distance
/// - Places API Autocomplete for search
class MapService {
  // TODO: For production, do NOT hardcode. Inject via env/remote config/secure storage.
  static const String _googleApiKey = 'AIzaSyCB-QgxR6AG-MIe0qnkM962tq-IBudjOcQ';

  /// Reverse geocode coordinates to a human-readable formatted address.
  /// Returns null on failure to allow callers to fall back gracefully.
  static Future<String?> reverseGeocode(double lat, double lng) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/geocode/json'
      '?latlng=$lat,$lng&key=$_googleApiKey',
    );

    final resp = await http.get(url);
    if (resp.statusCode != 200) return null;

    final data = json.decode(resp.body) as Map<String, dynamic>;
    if (data['status'] != 'OK' || (data['results'] as List).isEmpty) {
      return null;
    }

    final results = (data['results'] as List).cast<Map<String, dynamic>>();

    // Prefer specific components: district (admin level 2), city/locality, region, then country.
    String? pickComponent(List components, List<String> typesPriority) {
      for (final type in typesPriority) {
        final match = components.cast<Map<String, dynamic>>().firstWhere(
          (c) => (c['types'] as List?)?.contains(type) == true,
          orElse: () => {},
        );
        final name = match.isNotEmpty
            ? (match['long_name'] as String? ?? match['short_name'] as String?)
            : null;
        if (name != null && name.trim().isNotEmpty) {
          return name.trim();
        }
      }
      return null;
    }

    final components =
        (results.first['address_components'] as List<dynamic>?) ?? [];
    final preferred = pickComponent(components, const [
      'administrative_area_level_2', // district/county
      'locality',
      'administrative_area_level_1',
      'country',
    ]);
    if (preferred != null) return preferred;

    // Fallback: use formatted address but strip plus codes (e.g., "46HV+6WW Geita").
    final formatted = results.first['formatted_address'] as String?;
    if (formatted != null && formatted.trim().isNotEmpty) {
      final cleaned = formatted.replaceFirst(RegExp(r'^\S+\s+'), '');
      if (cleaned.trim().isNotEmpty) return cleaned.trim();
      return formatted.trim();
    }

    return null;
  }

  /// Fetch driving route using Google Directions API.
  /// Returns decoded polyline points and distance in km.
  static Future<Map<String, dynamic>> getRoute(LatLng start, LatLng end) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/directions/json'
      '?origin=${start.latitude},${start.longitude}'
      '&destination=${end.latitude},${end.longitude}'
      '&mode=driving&key=$_googleApiKey',
    );

    final resp = await http.get(url);
    if (resp.statusCode != 200) {
      throw Exception('Directions API failed: ${resp.statusCode}');
    }

    final data = json.decode(resp.body) as Map<String, dynamic>;
    if (data['status'] != 'OK') {
      throw Exception('Directions API error: ${data['status']}');
    }

    final routes = data['routes'] as List<dynamic>;
    if (routes.isEmpty) {
      throw Exception('No routes found');
    }

    final route = routes.first as Map<String, dynamic>;
    final legs = (route['legs'] as List).cast<Map<String, dynamic>>();
    final leg = legs.first;
    final distanceMeters = (leg['distance']['value'] as num).toDouble();
    final encoded = route['overview_polyline']['points'] as String;

    return {'distance_km': distanceMeters / 1000.0, 'polyline': encoded};
  }

  /// Decode encoded polyline string to a list of LatLng points.
  static List<LatLng> decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length;
    int lat = 0, lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  /// Places Autocomplete with optional location bias (for showing nearby establishments like pharmacies/food).
  /// Provide [location] and [radiusMeters] to bias results near the user.
  static Future<List<Map<String, dynamic>>> searchLocation(
    String query, {
    LatLng? location,
    int radiusMeters = 50000,
  }) async {
    final buffer = StringBuffer(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json'
      '?input=${Uri.encodeQueryComponent(query)}',
    );

    // Bias results toward user's vicinity for establishments and addresses.
    if (location != null) {
      buffer.write('&location=${location.latitude},${location.longitude}');
      buffer.write('&radius=$radiusMeters');
    }

    // Do not restrict types so we can include establishments (pharmacies/food/etc.)
    buffer.write('&key=$_googleApiKey');

    final url = Uri.parse(buffer.toString());
    final resp = await http.get(url);
    if (resp.statusCode != 200) {
      throw Exception('Places API failed: ${resp.statusCode}');
    }
    final data = json.decode(resp.body) as Map<String, dynamic>;
    if (data['status'] != 'OK' && data['status'] != 'ZERO_RESULTS') {
      throw Exception('Places API error: ${data['status']}');
    }
    final predictions = (data['predictions'] as List<dynamic>?) ?? [];
    return predictions.cast<Map<String, dynamic>>();
  }

  /// Resolve place_id to coordinates using Place Details
  static Future<LatLng> getPlaceLatLng(String placeId) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json'
      '?place_id=$placeId&fields=geometry/location&key=$_googleApiKey',
    );
    final resp = await http.get(url);
    if (resp.statusCode != 200) {
      throw Exception('Place Details failed: ${resp.statusCode}');
    }
    final data = json.decode(resp.body) as Map<String, dynamic>;
    if (data['status'] != 'OK') {
      throw Exception('Place Details error: ${data['status']}');
    }
    final loc = data['result']['geometry']['location'] as Map<String, dynamic>;
    return LatLng(
      (loc['lat'] as num).toDouble(),
      (loc['lng'] as num).toDouble(),
    );
  }
}
