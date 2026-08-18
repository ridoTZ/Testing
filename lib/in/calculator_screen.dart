import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:transit_customer_app/in/service/map_service.dart';
import 'dart:math';

import '../provider/theme_provider.dart';

const Color primaryBlue = Color(0xFF2B7FFF);

/// ===============================
/// CONFIG
/// ===============================
class GoogleConfig {
  static const String apiKey = 'google_maps_api_key_here';
  static const String countryCode = 'tz';
}

/// ===============================
/// MODELS
/// ===============================
class LocationCoordinates {
  final double latitude;
  final double longitude;

  LocationCoordinates({required this.latitude, required this.longitude});
}

/// ===============================
/// GOOGLE DIRECTIONS SERVICE
/// ===============================
class GooglePlacesService {
  final String apiKey;

  GooglePlacesService(this.apiKey);

  Future<List<LatLng>> directionsPolyline({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${origin.latitude},${origin.longitude}',
      'destination': '${destination.latitude},${destination.longitude}',
      'key': apiKey,
      'mode': 'driving',
    });

    final res = await http.get(uri);
    if (res.statusCode != 200) return [];

    final data = jsonDecode(res.body);
    final status = data['status'] ?? '';
    if (status != 'OK') return [];

    final routes = (data['routes'] as List<dynamic>? ?? []);
    if (routes.isEmpty) return [];

    final poly = routes.first['overview_polyline']?['points'];
    if (poly == null) return [];

    final points = PolylinePoints().decodePolyline(poly);
    return points.map((p) => LatLng(p.latitude, p.longitude)).toList();
  }

  Future<double> roadDistanceKm({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${origin.latitude},${origin.longitude}',
      'destination': '${destination.latitude},${destination.longitude}',
      'key': apiKey,
      'mode': 'driving',
    });

    final res = await http.get(uri);
    if (res.statusCode != 200) return _haversineKm(origin, destination);

    final data = jsonDecode(res.body);
    final status = data['status'] ?? '';
    if (status != 'OK') return _haversineKm(origin, destination);

    final route = (data['routes'] as List<dynamic>).first;
    final legs = (route['legs'] as List<dynamic>? ?? []);
    if (legs.isEmpty) return _haversineKm(origin, destination);

    final meters = (legs.first['distance']?['value'] as num?)?.toDouble();
    if (meters == null) return _haversineKm(origin, destination);

    return meters / 1000.0;
  }

  double _haversineKm(LatLng a, LatLng b) {
    const earth = 6371.0;
    final dLat = _deg2rad(b.latitude - a.latitude);
    final dLon = _deg2rad(b.longitude - a.longitude);

    final x = (sin(dLat / 2) * sin(dLat / 2)) +
        cos(_deg2rad(a.latitude)) *
            cos(_deg2rad(b.latitude)) *
            (sin(dLon / 2) * sin(dLon / 2));
    final c = 2 * atan2(sqrt(x), sqrt(1 - x));
    return earth * c;
  }

  double _deg2rad(double d) => d * (3.141592653589793 / 180.0);
}

/// ===============================
/// MAIN CALCULATOR SCREEN
/// ===============================
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

enum _ActiveSearchField { none, pickup, delivery, parking }

const Color _shimmerBaseColor = Color(0xFFE6E6E6);
const Color _shimmerHighlightColor = Color(0xFFF2F2F2);

class _CalculatorScreenState extends State<CalculatorScreen> {
  final _pickupCtrl = TextEditingController();
  final _deliveryCtrl = TextEditingController();
  final _parkingCtrl = TextEditingController();

  final _pickupFocusNode = FocusNode();
  final _deliveryFocusNode = FocusNode();
  final _parkingFocusNode = FocusNode();

  final _places = GooglePlacesService(GoogleConfig.apiKey);

  bool _loading = false;
  bool _isSearching = false;
  String? _error;
  double? _price;

  List<Map<String, dynamic>> _searchResults = [];
  Timer? _searchDebounce;
  Timer? _routeDebounce;

  _ActiveSearchField _activeSearchField = _ActiveSearchField.none;

  // truck
  LatLng? _truck;
  String _truckText = '...';
  bool _isLoadingLocation = false;
  String? _currentLocationName;

  // selected points
  LocationCoordinates? _pickup;
  LocationCoordinates? _delivery;
  LocationCoordinates? _parking;

  GoogleMapController? _map;

  // route polylines
  Set<Polyline> _polylines = {};
  static const double _samePlaceMeters = 150;

  // Distance tracking for D1, D2, D3
  double? _d1Distance; // Truck -> Pickup
  double? _d2Distance; // Pickup -> Delivery
  double? _d3Distance; // Delivery -> Parking

  // UI State: false = input screen, true = map screen
  bool _showMapScreen = false;

  @override
  void initState() {
    super.initState();

    _pickupCtrl.addListener(_onPickupTextChanged);
    _deliveryCtrl.addListener(_onDeliveryTextChanged);
    _parkingCtrl.addListener(_onParkingTextChanged);

    _pickupFocusNode.addListener(_onFocusChanged);
    _deliveryFocusNode.addListener(_onFocusChanged);
    _parkingFocusNode.addListener(_onFocusChanged);

    _initTruckLocation();
  }

  @override
  void dispose() {
    _pickupCtrl.removeListener(_onPickupTextChanged);
    _deliveryCtrl.removeListener(_onDeliveryTextChanged);
    _parkingCtrl.removeListener(_onParkingTextChanged);

    _pickupFocusNode.removeListener(_onFocusChanged);
    _deliveryFocusNode.removeListener(_onFocusChanged);
    _parkingFocusNode.removeListener(_onFocusChanged);

    _pickupCtrl.dispose();
    _deliveryCtrl.dispose();
    _parkingCtrl.dispose();

    _pickupFocusNode.dispose();
    _deliveryFocusNode.dispose();
    _parkingFocusNode.dispose();

    _searchDebounce?.cancel();
    _routeDebounce?.cancel();

    super.dispose();
  }

  void _clearSearchUi() {
    _searchDebounce?.cancel();
    if (!mounted) return;
    setState(() {
      _isSearching = false;
      _searchResults = [];
    });
  }

  void _onFocusChanged() {
    final pickupHasFocus = _pickupFocusNode.hasFocus;
    final deliveryHasFocus = _deliveryFocusNode.hasFocus;
    final parkingHasFocus = _parkingFocusNode.hasFocus;

    if (pickupHasFocus) {
      _activeSearchField = _ActiveSearchField.pickup;
    } else if (deliveryHasFocus) {
      _activeSearchField = _ActiveSearchField.delivery;
    } else if (parkingHasFocus) {
      _activeSearchField = _ActiveSearchField.parking;
    } else {
      _activeSearchField = _ActiveSearchField.none;
    }

    if (_activeSearchField == _ActiveSearchField.none) {
      _clearSearchUi();
      return;
    }

    if (_activeSearchField == _ActiveSearchField.pickup &&
        _pickupCtrl.text.trim().isNotEmpty) {
      _performSearch(_pickupCtrl.text);
    } else if (_activeSearchField == _ActiveSearchField.delivery &&
        _deliveryCtrl.text.trim().isNotEmpty) {
      _performSearch(_deliveryCtrl.text);
    } else if (_activeSearchField == _ActiveSearchField.parking &&
        _parkingCtrl.text.trim().isNotEmpty) {
      _performSearch(_parkingCtrl.text);
    } else {
      _clearSearchUi();
    }
  }

  void _onPickupTextChanged() {
    if (_activeSearchField == _ActiveSearchField.pickup &&
        _pickupFocusNode.hasFocus) {
      _performSearch(_pickupCtrl.text);
    }
  }

  void _onDeliveryTextChanged() {
    if (_activeSearchField == _ActiveSearchField.delivery &&
        _deliveryFocusNode.hasFocus) {
      _performSearch(_deliveryCtrl.text);
    }
  }

  void _onParkingTextChanged() {
    if (_activeSearchField == _ActiveSearchField.parking &&
        _parkingFocusNode.hasFocus) {
      _performSearch(_parkingCtrl.text);
    }
  }

  Future<void> _performSearch(String query) async {
    _searchDebounce?.cancel();

    if (query.trim().isEmpty) {
      _clearSearchUi();
      return;
    }

    if (mounted) setState(() => _isSearching = true);

    final expectedField = _activeSearchField;

    _searchDebounce = Timer(const Duration(milliseconds: 500), () async {
      if (!mounted || _activeSearchField != expectedField) return;

      try {
        final userBias = _truck;

        final results = await MapService.searchLocation(
          query,
          location: userBias,
          radiusMeters: 50000,
        );

        if (!mounted || _activeSearchField != expectedField) return;

        setState(() {
          _searchResults = results;
          _isSearching = false;
        });
      } catch (e) {
        debugPrint('Error during search: $e');
        if (!mounted) return;
        setState(() => _isSearching = false);
      }
    });
  }

  Future<void> _initTruckLocation() async {
    setState(() {
      _truckText = 'Getting location...';
      _isLoadingLocation = true;
    });

    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() {
          _truckText = 'Location services are disabled';
          _isLoadingLocation = false;
        });
        return;
      }

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        setState(() {
          _truckText = 'Location permission denied';
          _isLoadingLocation = false;
        });
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      _truck = LatLng(pos.latitude, pos.longitude);

      final name = await _reverseGeocodeName(pos.latitude, pos.longitude);

      setState(() {
        _truckText = name.isNotEmpty ? name : 'Current location';
        _currentLocationName = name;
        _isLoadingLocation = false;
      });
    } catch (e) {
      setState(() {
        _truckText = 'Error: $e';
        _isLoadingLocation = false;
      });
    }
  }

  Future<String> _reverseGeocodeName(double lat, double lng) async {
    try {
      final name = await MapService.reverseGeocode(lat, lng);
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } catch (_) {}
    return '';
  }

  void _moveCamera(LatLng p, {double zoom = 12}) {
    _map?.animateCamera(
        CameraUpdate.newCameraPosition(CameraPosition(target: p, zoom: zoom)));
  }

  bool _samePlace(LatLng a, LatLng b) {
    final meters = Geolocator.distanceBetween(
        a.latitude, a.longitude, b.latitude, b.longitude);
    return meters <= _samePlaceMeters;
  }

  Future<void> _selectLocation(Map<String, dynamic> result) async {
    try {
      _searchDebounce?.cancel();
      if (mounted) {
        setState(() {
          _isSearching = false;
          _searchResults = [];
        });
      }

      final placeId = result['place_id'] as String;
      final name = (result['description'] as String?)?.trim().isNotEmpty == true
          ? result['description'] as String
          : 'Unknown location';

      final placeLatLng = await MapService.getPlaceLatLng(placeId);

      setState(() {
        if (_activeSearchField == _ActiveSearchField.pickup) {
          _pickupCtrl.text = name;
          _pickup = LocationCoordinates(
            latitude: placeLatLng.latitude,
            longitude: placeLatLng.longitude,
          );
          _pickupFocusNode.unfocus();
        } else if (_activeSearchField == _ActiveSearchField.delivery) {
          _deliveryCtrl.text = name;
          _delivery = LocationCoordinates(
            latitude: placeLatLng.latitude,
            longitude: placeLatLng.longitude,
          );
          _deliveryFocusNode.unfocus();
        } else if (_activeSearchField == _ActiveSearchField.parking) {
          _parkingCtrl.text = name;
          _parking = LocationCoordinates(
            latitude: placeLatLng.latitude,
            longitude: placeLatLng.longitude,
          );
          _parkingFocusNode.unfocus();
        }

        _searchResults = [];
        _isSearching = false;
        _activeSearchField = _ActiveSearchField.none;
        _error = null;
      });
    } catch (e) {
      debugPrint('Error selecting location: $e');
    }
  }

  Future<void> _getCurrentLocation() async {
    if (_truck == null) {
      await _initTruckLocation();
      if (_truck == null) return;
    }

    setState(() {
      _pickupCtrl.text = _currentLocationName ?? _truckText;
      _pickup = LocationCoordinates(
        latitude: _truck!.latitude,
        longitude: _truck!.longitude,
      );
      _isSearching = false;
      _searchResults = [];
      _activeSearchField = _ActiveSearchField.none;
    });
  }

  Future<void> _buildRoutesAndCalculate() async {
    if (_truck == null || _pickup == null || _delivery == null) return;

    setState(() {
      _loading = true;
      _error = null;
      _price = null;
      _d1Distance = null;
      _d2Distance = null;
      _d3Distance = null;
      _polylines = {};
    });

    try {
      final List<Polyline> lines = [];
      final pickupLatLng = LatLng(_pickup!.latitude, _pickup!.longitude);
      final deliveryLatLng = LatLng(_delivery!.latitude, _delivery!.longitude);
      final parking = _parking ??
          LocationCoordinates(
            latitude: _pickup!.latitude,
            longitude: _pickup!.longitude,
          );
      final parkingLatLng = LatLng(parking.latitude, parking.longitude);

      // D1: Truck -> Pickup (only if different)
      if (!_samePlace(_truck!, pickupLatLng)) {
        final d1 = await _places.roadDistanceKm(
            origin: _truck!, destination: pickupLatLng);
        _d1Distance = d1;

        final pts1 = await _places.directionsPolyline(
            origin: _truck!, destination: pickupLatLng);
        if (pts1.isNotEmpty) {
          lines.add(Polyline(
            polylineId: const PolylineId('d1_truck_pickup'),
            points: pts1,
            width: 5,
            color: Colors.blue,
          ));
        }
      }

      // D2: Pickup -> Delivery (always)
      final d2 = await _places.roadDistanceKm(
          origin: pickupLatLng, destination: deliveryLatLng);
      _d2Distance = d2;

      final pts2 = await _places.directionsPolyline(
          origin: pickupLatLng, destination: deliveryLatLng);
      if (pts2.isNotEmpty) {
        lines.add(Polyline(
          polylineId: const PolylineId('d2_pickup_delivery'),
          points: pts2,
          width: 6,
          color: Colors.green,
        ));
      }

      // D3: Delivery -> Parking (only if different)
      if (!_samePlace(deliveryLatLng, parkingLatLng)) {
        final d3 = await _places.roadDistanceKm(
            origin: deliveryLatLng, destination: parkingLatLng);
        _d3Distance = d3;

        final pts3 = await _places.directionsPolyline(
            origin: deliveryLatLng, destination: parkingLatLng);
        if (pts3.isNotEmpty) {
          lines.add(Polyline(
            polylineId: const PolylineId('d3_delivery_parking'),
            points: pts3,
            width: 5,
            color: Colors.orange,
          ));
        }
      }

      // Calculate price
      final p = await _calculateTransportPriceSmart(
        truck: _truck!,
        pickup: pickupLatLng,
        delivery: deliveryLatLng,
        parking: parkingLatLng,
        baseRiskFactor: 1.0,
      );

      setState(() {
        _polylines = lines.toSet();
        _price = p;
        _loading = false;
        _showMapScreen = true; // ✅ Switch to map screen
      });

      // Move camera to show the full route
      _moveCamera(pickupLatLng, zoom: 11);
    } catch (e) {
      setState(() {
        _error = 'Error: $e';
        _loading = false;
      });
    }
  }

  Future<double> _calculateTransportPriceSmart({
    required LatLng truck,
    required LatLng pickup,
    required LatLng delivery,
    required LatLng parking,
    required double baseRiskFactor,
  }) async {
    final supabase = Supabase.instance.client;

    Map<String, dynamic>? row;
    try {
      row = await supabase
          .from('price_calculations')
          .select('fuel_rate, base_price, created_at')
          .eq('status', true)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
    } catch (_) {}

    row ??= await supabase
        .from('price_calculations')
        .select('fuel_rate, base_price, created_at')
        .order('created_at', ascending: false)
        .limit(1)
        .single();

    final fuelRate = (row['fuel_rate'] as num).toDouble();
    final baseFixed = (row['base_price'] as num).toDouble();

    double total = 0;

    if (!_samePlace(truck, pickup)) {
      final d1 = await _places.roadDistanceKm(origin: truck, destination: pickup);
      final road1 = await _roadFactor(d1);
      final delay1 = await _delayFactor(d1);
      final r1 = baseRiskFactor + road1 + delay1;
      total += r1 * d1 * fuelRate;
    }

    final d2 = await _places.roadDistanceKm(origin: pickup, destination: delivery);
    final road2 = await _roadFactor(d2);
    final delay2 = await _delayFactor(d2);
    final r2 = baseRiskFactor + road2 + delay2;
    total += r2 * d2 * fuelRate;

    if (!_samePlace(delivery, parking)) {
      final d3 =
          await _places.roadDistanceKm(origin: delivery, destination: parking);
      final road3 = await _roadFactor(d3);
      final delay3 = await _delayFactor(d3);
      final r3 = baseRiskFactor + road3 + delay3;
      total += r3 * d3 * fuelRate;
    }

    return total + baseFixed;
  }

  Future<double> _roadFactor(double distanceKm) async {
    return 0.1;
  }

  Future<double> _delayFactor(double distanceKm) async {
    if (distanceKm >= 200) return 0.05;
    if (distanceKm >= 80) return 0.02;
    return 0.0;
  }

  void _goBackToInputs() {
    setState(() {
      _showMapScreen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final showingResults = _searchResults.isNotEmpty || _isSearching;

    return WillPopScope(
      onWillPop: () async {
        if (_showMapScreen) {
          _goBackToInputs();
          return false;
        }
        if (showingResults) {
          _pickupFocusNode.unfocus();
          _deliveryFocusNode.unfocus();
          _parkingFocusNode.unfocus();
          _activeSearchField = _ActiveSearchField.none;
          _clearSearchUi();
          return false;
        }
        return true;
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: Icon(
              _showMapScreen ? Icons.close : Icons.arrow_back,
              color: Colors.black87,
              size: 28,
            ),
            onPressed: () {
              if (_showMapScreen) {
                _goBackToInputs();
              } else {
                Navigator.pop(context);
              }
            },
          ),
          title: Text(
            _showMapScreen ? 'Route Preview' : 'calculator.title'.tr(),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w400,
              color: Colors.black87,
            ),
          ),
          actions: _showMapScreen
              ? null
              : [
                  IconButton(
                    icon: Icon(
                      themeProvider.isDarkMode
                          ? Icons.dark_mode
                          : Icons.light_mode,
                      color: Colors.black87,
                    ),
                    onPressed: themeProvider.toggleTheme,
                  ),
                ],
        ),
        body: _showMapScreen ? _buildMapScreen() : _buildInputScreen(),
      ),
    );
  }

  Widget _buildInputScreen() {
    final showingResults = _searchResults.isNotEmpty || _isSearching;

    return Column(
      children: [
        // Inputs Section
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Truck location info
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.withOpacity(0.15)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.local_shipping,
                        color: primaryBlue, size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _truckText,
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    if (!_isLoadingLocation)
                      IconButton(
                        onPressed: _initTruckLocation,
                        icon: const Icon(Icons.refresh, color: primaryBlue),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Pickup Field
              _buildLocationField(
                controller: _pickupCtrl,
                focusNode: _pickupFocusNode,
                hint: 'Choose pickup location',
                icon: Icons.location_on_outlined,
                circleColor: primaryBlue,
                onClear: () {
                  setState(() {
                    _pickupCtrl.clear();
                    _pickup = null;
                    _error = null;
                    _activeSearchField = _ActiveSearchField.none;
                    _searchResults = [];
                    _isSearching = false;
                  });
                },
              ),
              const SizedBox(height: 12),

              // Delivery Field
              _buildLocationField(
                controller: _deliveryCtrl,
                focusNode: _deliveryFocusNode,
                hint: 'Choose delivery location',
                icon: Icons.search,
                circleColor: null,
                onClear: () {
                  setState(() {
                    _deliveryCtrl.clear();
                    _delivery = null;
                    _error = null;
                    _activeSearchField = _ActiveSearchField.none;
                    _searchResults = [];
                    _isSearching = false;
                  });
                },
              ),
              const SizedBox(height: 12),

              // Parking Field (Optional)
              _buildLocationField(
                controller: _parkingCtrl,
                focusNode: _parkingFocusNode,
                hint: 'Parking/base (optional)',
                icon: Icons.local_parking_outlined,
                circleColor: null,
                onClear: () {
                  setState(() {
                    _parkingCtrl.clear();
                    _parking = null;
                    _error = null;
                    _activeSearchField = _ActiveSearchField.none;
                    _searchResults = [];
                    _isSearching = false;
                  });
                },
              ),
            ],
          ),
        ),

        // Results / Empty
        Expanded(
          child: showingResults
              ? (_isSearching
                  ? const _ShimmerListPlaceholder()
                  : _buildSearchResults())
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: _isLoadingLocation
                        ? const _ShimmerListPlaceholder(count: 3)
                        : const SizedBox.shrink(),
                  ),
                ),
        ),

        // Calculate Button
        if (!showingResults) _buildCalculateButton(),
      ],
    );
  }

  Widget _buildLocationField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hint,
    required IconData icon,
    required Color? circleColor,
    required VoidCallback onClear,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: focusNode.hasFocus
              ? primaryBlue.withOpacity(0.5)
              : Colors.transparent,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          circleColor != null
              ? Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    border: Border.all(color: circleColor, width: 4),
                  ),
                )
              : Icon(icon, color: Colors.grey[600], size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                  color: Colors.grey[600],
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w400,
                color: Colors.black87,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              icon: Icon(Icons.clear, color: Colors.grey[600], size: 20),
              onPressed: onClear,
            ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _searchResults.length + 1,
      itemBuilder: (context, index) {
        if (index == _searchResults.length) {
          return Column(
            children: [
              Divider(height: 1, color: Colors.grey[300]),
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F5F5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.my_location,
                      color: Colors.black87, size: 20),
                ),
                title: Text(
                  _currentLocationName ?? 'Current location',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: Colors.black87,
                  ),
                ),
                onTap: _getCurrentLocation,
              ),
            ],
          );
        }

        final result = _searchResults[index];
        final name = result['description'] as String? ?? 'Unknown';
        final mainText =
            result['structured_formatting']?['main_text'] as String? ?? name;
        final secondaryText =
            result['structured_formatting']?['secondary_text'] as String?;

        IconData iconData = Icons.location_on_outlined;
        if (name.toLowerCase().contains('airport')) {
          iconData = Icons.flight_outlined;
        } else if (name.toLowerCase().contains('bus')) {
          iconData = Icons.shopping_bag_outlined;
        }

        return Column(
          children: [
            if (index > 0) Divider(height: 1, color: Colors.grey[300]),
            ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: Color(0xFFF5F5F5),
                  shape: BoxShape.circle,
                ),
                child: Icon(iconData, color: Colors.black87, size: 20),
              ),
              title: Text(
                mainText,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: Colors.black87,
                ),
              ),
              subtitle: secondaryText != null
                  ? Text(
                      secondaryText,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Colors.grey[700],
                      ),
                    )
                  : null,
              onTap: () => _selectLocation(result),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCalculateButton() {
    final canCalculate = _pickup != null && _delivery != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null)
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.red.withOpacity(0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(_error!,
                          style: TextStyle(color: Colors.red.shade700)),
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: (canCalculate && !_loading)
                    ? _buildRoutesAndCalculate
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  disabledBackgroundColor: primaryBlue.withOpacity(0.55),
                  disabledForegroundColor: Colors.white.withOpacity(0.9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _loading
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : const Text(
                        'Calculate',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.2,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapScreen() {
    final markers = <Marker>{
      if (_truck != null)
        Marker(
          markerId: const MarkerId('truck'),
          position: _truck!,
          infoWindow: const InfoWindow(title: 'Truck'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        ),
      if (_pickup != null)
        Marker(
          markerId: const MarkerId('pickup'),
          position: LatLng(_pickup!.latitude, _pickup!.longitude),
          infoWindow: InfoWindow(title: _pickupCtrl.text),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
      if (_delivery != null)
        Marker(
          markerId: const MarkerId('delivery'),
          position: LatLng(_delivery!.latitude, _delivery!.longitude),
          infoWindow: InfoWindow(title: _deliveryCtrl.text),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      if (_parking != null)
        Marker(
          markerId: const MarkerId('parking'),
          position: LatLng(_parking!.latitude, _parking!.longitude),
          infoWindow: InfoWindow(title: _parkingCtrl.text),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
        ),
    };

    double totalDistance = 0;
    if (_d1Distance != null) totalDistance += _d1Distance!;
    if (_d2Distance != null) totalDistance += _d2Distance!;
    if (_d3Distance != null) totalDistance += _d3Distance!;

    return Stack(
      children: [
        // Full Map
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: _truck ?? const LatLng(-6.7924, 39.2083),
            zoom: 12,
          ),
          onMapCreated: (c) => _map = c,
          markers: markers,
          polylines: _polylines,
          myLocationEnabled: true,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
        ),

        // Bottom Info Card
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Route Flow
                const Text(
                  'Route Flow',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),

                // D1, D2, D3
                if (_d1Distance != null) ...[
                  _buildRouteStep(
                    _truckText,
                    _pickupCtrl.text,
                    _d1Distance!,
                    Colors.blue,
                  ),
                  const SizedBox(height: 8),
                ],
                _buildRouteStep(
                  _pickupCtrl.text,
                  _deliveryCtrl.text,
                  _d2Distance ?? 0,
                  Colors.green,
                ),
                if (_d3Distance != null) ...[
                  const SizedBox(height: 8),
                  _buildRouteStep(
                    _deliveryCtrl.text,
                    _parkingCtrl.text,
                    _d3Distance!,
                    Colors.orange,
                  ),
                ],

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Total Distance
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total Distance',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    Text(
                      '${totalDistance.toStringAsFixed(1)} km',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: primaryBlue,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Estimated Price
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: [primaryBlue, Colors.blue.shade800],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Estimated Price',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'TZS ${NumberFormat('#,##0.00', 'en_US').format(_price ?? 0)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRouteStep(String from, String to, double distance, Color color) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 40,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                from,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.black87,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.arrow_downward, size: 12, color: Colors.grey[600]),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      to,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey[700],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${distance.toStringAsFixed(1)} km',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

// Shimmer placeholder
class _ShimmerListPlaceholder extends StatefulWidget {
  const _ShimmerListPlaceholder({this.count = 5});

  final int count;

  @override
  State<_ShimmerListPlaceholder> createState() =>
      _ShimmerListPlaceholderState();
}

class _ShimmerListPlaceholderState extends State<_ShimmerListPlaceholder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _animation = Tween<double>(begin: 0.35, end: 0.9).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: widget.count,
      itemBuilder: (context, index) {
        return Padding(
          padding: EdgeInsets.only(bottom: index == widget.count - 1 ? 0 : 12),
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, _) {
              return Opacity(
                opacity: _animation.value,
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        color: _shimmerBaseColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 12,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: _shimmerBaseColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            height: 10,
                            width: 160,
                            decoration: BoxDecoration(
                              color: _shimmerHighlightColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}