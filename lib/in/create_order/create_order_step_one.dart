import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../theme.dart';
import '../service/map_service.dart';

const Color _shimmerBaseColor = Color(0xFFE6E6E6);
const Color _shimmerHighlightColor = Color(0xFFF2F2F2);

// Custom class to store location coordinates
class LocationCoordinates {
  final double latitude;
  final double longitude;

  LocationCoordinates({required this.latitude, required this.longitude});
}

class CreateOrderStepOne extends StatefulWidget {
  const CreateOrderStepOne({super.key});

  @override
  State<CreateOrderStepOne> createState() => _CreateOrderStepOneState();
}

enum _ActiveSearchField { none, pickup, destination }

class _CreateOrderStepOneState extends State<CreateOrderStepOne> {
  final _pickupController = TextEditingController();
  final _destinationController = TextEditingController();

  final _pickupNoteController = TextEditingController();
  final _destinationNoteController = TextEditingController();

  final _pickupFocusNode = FocusNode();
  final _destinationFocusNode = FocusNode();

  final _pickupNoteFocusNode = FocusNode();
  final _destinationNoteFocusNode = FocusNode();

  bool _isLoadingLocation = false;
  bool _isSearching = false;
  List<Map<String, dynamic>> _searchResults = [];

  // ✅ Separate debounce timers (IMPORTANT)
  Timer? _searchDebounce;
  Timer? _routeDebounce;

  bool _isPickupFieldActive = true;
  bool _didPrefillFromArgs = false;
  bool _autoReorderNavigationTriggered = false;
  String? _reorderTruckType;

  LocationCoordinates? _pickupLatLng;
  LocationCoordinates? _destinationLatLng;

  String? _currentLocationName;

  double? _estimatedDistance;
  bool _isCalculatingRoute = false;

  // Notes visibility (slide open)
  bool _showPickupNote = false;
  bool _showDestinationNote = false;

  // ✅ Only search when pickup or destination field is focused (NOT notes)
  _ActiveSearchField _activeSearchField = _ActiveSearchField.none;

  // Field readiness
  bool get _hasAllFields =>
      _pickupController.text.trim().isNotEmpty &&
      _destinationController.text.trim().isNotEmpty &&
      _pickupLatLng != null &&
      _destinationLatLng != null &&
      _pickupNoteController.text.trim().isNotEmpty &&
      _destinationNoteController.text.trim().isNotEmpty;

  // Continue button visibility (show as soon as fields ready, even if distance pending)
  bool get _canShowContinue => _hasAllFields && !_isCalculatingRoute;

  // Final continue enablement requires distance to be ready
  bool get _canContinue =>
      _hasAllFields && !_isCalculatingRoute && _estimatedDistance != null;

  @override
  void initState() {
    super.initState();

    _pickupController.addListener(_onPickupTextChanged);
    _destinationController.addListener(_onDestinationTextChanged);

    _pickupFocusNode.addListener(_onFocusChanged);
    _destinationFocusNode.addListener(_onFocusChanged);

    // ✅ Notes focus should never show search results
    _pickupNoteFocusNode.addListener(_onFocusChanged);
    _destinationNoteFocusNode.addListener(_onFocusChanged);

    // If notes change and route is possible, try recalculating (debounced)
    _pickupNoteController.addListener(_maybeRecalculateRoute);
    _destinationNoteController.addListener(_maybeRecalculateRoute);

    _getCurrentLocation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prefillFromReorderArgumentsIfNeeded();
  }

  @override
  void dispose() {
    _pickupController.removeListener(_onPickupTextChanged);
    _destinationController.removeListener(_onDestinationTextChanged);

    _pickupFocusNode.removeListener(_onFocusChanged);
    _destinationFocusNode.removeListener(_onFocusChanged);

    _pickupNoteFocusNode.removeListener(_onFocusChanged);
    _destinationNoteFocusNode.removeListener(_onFocusChanged);

    _pickupNoteController.removeListener(_maybeRecalculateRoute);
    _destinationNoteController.removeListener(_maybeRecalculateRoute);

    _pickupController.dispose();
    _destinationController.dispose();
    _pickupNoteController.dispose();
    _destinationNoteController.dispose();

    _pickupFocusNode.dispose();
    _destinationFocusNode.dispose();
    _pickupNoteFocusNode.dispose();
    _destinationNoteFocusNode.dispose();

    // ✅ cancel both timers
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

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return double.tryParse(value.toString());
  }

  void _prefillFromReorderArgumentsIfNeeded() {
    if (_didPrefillFromArgs) return;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is! Map<String, dynamic>) {
      _didPrefillFromArgs = true;
      return;
    }

    final isReorder = args['is_reorder'] == true;
    if (!isReorder) {
      _didPrefillFromArgs = true;
      return;
    }

    _didPrefillFromArgs = true;

    final pickup = (args['pickup']?.toString() ?? '').trim();
    final destination = (args['destination']?.toString() ?? '').trim();
    final pickupNote = (args['pickup_note']?.toString() ?? '').trim();
    final destinationNote = (args['destination_note']?.toString() ?? '').trim();

    final pickupLat = _toDouble(args['pickup_latitude']);
    final pickupLng = _toDouble(args['pickup_longitude']);
    final destinationLat = _toDouble(args['destination_latitude']);
    final destinationLng = _toDouble(args['destination_longitude']);
    final distance = _toDouble(args['distance']);
    _reorderTruckType = args['truck_type']?.toString();

    setState(() {
      if (pickup.isNotEmpty) {
        _pickupController.text = pickup;
        _currentLocationName = pickup;
      }
      if (destination.isNotEmpty) {
        _destinationController.text = destination;
      }

      _pickupNoteController.text = pickupNote;
      _destinationNoteController.text = destinationNote;

      _showPickupNote = true;
      _showDestinationNote = true;

      if (pickupLat != null && pickupLng != null) {
        _pickupLatLng = LocationCoordinates(
          latitude: pickupLat,
          longitude: pickupLng,
        );
      }
      if (destinationLat != null && destinationLng != null) {
        _destinationLatLng = LocationCoordinates(
          latitude: destinationLat,
          longitude: destinationLng,
        );
      }

      if (distance != null && distance > 0) {
        _estimatedDistance = distance;
      }
    });

    final shouldAutoContinue = args['auto_continue_reorder'] == true;
    if (shouldAutoContinue) {
      Future.microtask(_autoContinueReorderToTruckSelection);
    }
  }

  Map<String, dynamic> _buildOrderArguments() {
    return {
      'pickup': _pickupController.text,
      'destination': _destinationController.text,
      'pickup_note': _pickupNoteController.text,
      'destination_note': _destinationNoteController.text,
      'distance': _estimatedDistance,
      'pickup_latitude': _pickupLatLng!.latitude,
      'pickup_longitude': _pickupLatLng!.longitude,
      'destination_latitude': _destinationLatLng!.latitude,
      'destination_longitude': _destinationLatLng!.longitude,
    };
  }

  Future<void> _autoContinueReorderToTruckSelection() async {
    if (_autoReorderNavigationTriggered || !mounted) return;

    final truckType = _reorderTruckType?.trim();
    if (truckType == null || truckType.isEmpty) return;

    if (!_hasAllFields) return;

    if (_estimatedDistance == null &&
        _pickupLatLng != null &&
        _destinationLatLng != null) {
      await _calculateRouteAndDistance();
    }

    if (!mounted || _estimatedDistance == null) return;

    _autoReorderNavigationTriggered = true;
    final args = {
      ..._buildOrderArguments(),
      'truck_type': truckType,
      'auto_select_truck_type': true,
      'auto_continue_to_truck_selection': true,
      'is_reorder': true,
    };

    Navigator.pushReplacementNamed(
      context,
      '/select_truck_type',
      arguments: args,
    );
  }

  void _onFocusChanged() {
    // Decide which field is allowed to search
    final pickupHasFocus = _pickupFocusNode.hasFocus;
    final destHasFocus = _destinationFocusNode.hasFocus;

    // Notes focus should never show search
    final notesHasFocus =
        _pickupNoteFocusNode.hasFocus || _destinationNoteFocusNode.hasFocus;

    if (notesHasFocus) {
      _activeSearchField = _ActiveSearchField.none;
    } else if (pickupHasFocus) {
      _activeSearchField = _ActiveSearchField.pickup;
    } else if (destHasFocus) {
      _activeSearchField = _ActiveSearchField.destination;
    } else {
      _activeSearchField = _ActiveSearchField.none;
    }

    setState(() {
      _isPickupFieldActive = pickupHasFocus;
    });

    // If not focusing pickup/destination, instantly hide any search UI
    if (_activeSearchField == _ActiveSearchField.none) {
      _clearSearchUi();
      return;
    }

    // If pickup/destination field is clicked, start searching (only if there's text)
    if (_activeSearchField == _ActiveSearchField.pickup &&
        _pickupController.text.trim().isNotEmpty) {
      _performSearch(_pickupController.text, true);
    } else if (_activeSearchField == _ActiveSearchField.destination &&
        _destinationController.text.trim().isNotEmpty) {
      _performSearch(_destinationController.text, false);
    } else {
      // No text yet -> don't show shimmer/results
      _clearSearchUi();
    }
  }

  void _onPickupTextChanged() {
    // ✅ Search only when pickup field is focused (NOT notes)
    if (_activeSearchField == _ActiveSearchField.pickup &&
        _pickupFocusNode.hasFocus) {
      _performSearch(_pickupController.text, true);
    }
  }

  void _onDestinationTextChanged() {
    // ✅ Search only when destination field is focused (NOT notes)
    if (_activeSearchField == _ActiveSearchField.destination &&
        _destinationFocusNode.hasFocus) {
      _performSearch(_destinationController.text, false);
    }
  }

  void _maybeRecalculateRoute() {
    if (_pickupLatLng == null || _destinationLatLng == null) return;

    // ✅ Debounce route calls while typing notes (separate timer)
    _routeDebounce?.cancel();
    _routeDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted) _calculateRouteAndDistance();
    });

    if (mounted) setState(() {});
  }

  Future<void> _performSearch(String query, bool isPickup) async {
    // ✅ Hard gate: only allow search for currently-focused main field
    final allowed = isPickup
        ? (_activeSearchField == _ActiveSearchField.pickup &&
              _pickupFocusNode.hasFocus)
        : (_activeSearchField == _ActiveSearchField.destination &&
              _destinationFocusNode.hasFocus);

    if (!allowed) return;

    // ✅ Separate debounce for search to keep UX smooth
    _searchDebounce?.cancel();

    if (query.trim().isEmpty) {
      _clearSearchUi();
      return;
    }

    if (mounted) setState(() => _isSearching = true);

    final expectedField = isPickup
        ? _ActiveSearchField.pickup
        : _ActiveSearchField.destination;

    _searchDebounce = Timer(const Duration(milliseconds: 500), () async {
      // If focus moved to notes/other field while waiting, do nothing
      if (!mounted || _activeSearchField != expectedField) return;

      try {
        final userBias = _pickupLatLng != null
            ? LatLng(_pickupLatLng!.latitude, _pickupLatLng!.longitude)
            : null;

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
        // ignore: avoid_print
        print('Error during search: $e');
        if (!mounted) return;
        setState(() => _isSearching = false);
      }
    });
  }

  Future<geo.Position?> _getUserPosition() async {
    try {
      geo.LocationPermission permission =
          await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
        if (permission == geo.LocationPermission.denied) return null;
      }
      if (permission == geo.LocationPermission.deniedForever) return null;

      return await geo.Geolocator.getCurrentPosition(
        desiredAccuracy: geo.LocationAccuracy.high,
      );
    } catch (e) {
      // ignore: avoid_print
      print('Error getting position: $e');
      return null;
    }
  }

  /// Tries to get a nice human-readable place name from your MapService.
  Future<String> _reverseGeocodeName(double lat, double lng) async {
    try {
      final name = await MapService.reverseGeocode(lat, lng);
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } catch (_) {
      // fallback below
    }
    return '';
  }

  Future<void> _getCurrentLocation() async {
    setState(() => _isLoadingLocation = true);

    try {
      final position = await _getUserPosition();
      if (position == null) return;

      final name = await _reverseGeocodeName(
        position.latitude,
        position.longitude,
      );

      if (_didPrefillFromArgs &&
          _pickupController.text.trim().isNotEmpty &&
          _pickupLatLng != null) {
        return;
      }

      if (!mounted) return;
      setState(() {
        _pickupController.text = name;
        _currentLocationName = name;
        _pickupLatLng = LocationCoordinates(
          latitude: position.latitude,
          longitude: position.longitude,
        );
        _showPickupNote = true;

        // ✅ stop any search/shimmer if current location is applied
        _isSearching = false;
        _searchResults = [];
      });

      // ✅ Do NOT force showing search list when notes are going to be focused.
      // If you want results, user can click pickup field again.
      // _performSearch(name, true);

      // Focus pickup notes for modern flow
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) _pickupNoteFocusNode.requestFocus();
      });
    } catch (e) {
      // ignore: avoid_print
      print('Error getting location: $e');
    } finally {
      if (mounted) setState(() => _isLoadingLocation = false);
    }
  }

  Future<void> _calculateRouteAndDistance() async {
    if (_pickupLatLng == null || _destinationLatLng == null) return;
    if (!mounted) return;

    setState(() {
      _isCalculatingRoute = true;
      _estimatedDistance = null;
    });

    try {
      final start = LatLng(_pickupLatLng!.latitude, _pickupLatLng!.longitude);
      final end = LatLng(
        _destinationLatLng!.latitude,
        _destinationLatLng!.longitude,
      );

      final routeData = await MapService.getRoute(start, end);
      final distanceKm = routeData['distance_km'] as double;

      if (!mounted) return;

      setState(() {
        _estimatedDistance = (distanceKm > 0) ? distanceKm : null;
        _isCalculatingRoute = false;
      });
    } catch (e) {
      // ignore: avoid_print
      print('Routing failed: $e');
      if (!mounted) return;
      setState(() => _isCalculatingRoute = false);
    }
  }

  Future<void> _openMapPicker(bool isPickup) async {
    final current = isPickup ? _pickupLatLng : _destinationLatLng;
    LocationCoordinates? initial = current;

    if (initial == null) {
      final pos = await _getUserPosition();
      if (pos != null) {
        initial = LocationCoordinates(
          latitude: pos.latitude,
          longitude: pos.longitude,
        );
      }
    }

    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ManualLocationPickerPage(
          title: isPickup
              ? 'Select pickup location'
              : 'Select dropoff location',
          initialLatitude: initial?.latitude,
          initialLongitude: initial?.longitude,
        ),
      ),
    );

    if (!mounted || result == null) return;

    final lat = result['latitude'] as double?;
    final lng = result['longitude'] as double?;
    final name = (result['name'] as String?)?.trim() ?? '';
    if (lat == null || lng == null) return;

    setState(() {
      if (isPickup) {
        _pickupController.text = name.isNotEmpty ? name : 'Selected location';
        _pickupLatLng = LocationCoordinates(latitude: lat, longitude: lng);
        _showPickupNote = true;
      } else {
        _destinationController.text = name.isNotEmpty
            ? name
            : 'Selected location';
        _destinationLatLng = LocationCoordinates(latitude: lat, longitude: lng);
        _showDestinationNote = true;
      }

      _activeSearchField = _ActiveSearchField.none;
      _isSearching = false;
      _searchResults = [];
    });

    _pickupFocusNode.unfocus();
    _destinationFocusNode.unfocus();

    if (_pickupLatLng != null && _destinationLatLng != null) {
      _calculateRouteAndDistance();
    }
  }

  void _selectLocation(Map<String, dynamic> result, bool isPickup) async {
    try {
      // ✅ stop search/shimmer immediately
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
        if (isPickup) {
          _pickupController.text = name;
          _pickupLatLng = LocationCoordinates(
            latitude: placeLatLng.latitude,
            longitude: placeLatLng.longitude,
          );
          _pickupFocusNode.unfocus();
          _showPickupNote = true;
        } else {
          _destinationController.text = name;
          _destinationLatLng = LocationCoordinates(
            latitude: placeLatLng.latitude,
            longitude: placeLatLng.longitude,
          );
          _destinationFocusNode.unfocus();
          _showDestinationNote = true;
        }

        // ✅ ensure results are cleared and searching is off
        _searchResults = [];
        _isSearching = false;
        _activeSearchField = _ActiveSearchField.none;
      });

      // Move focus to corresponding notes
      Future.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        if (isPickup) {
          _pickupNoteFocusNode.requestFocus();
        } else {
          _destinationNoteFocusNode.requestFocus();
        }
      });

      // Calculate route once both points exist
      if (_pickupLatLng != null && _destinationLatLng != null) {
        _calculateRouteAndDistance();
      }
    } catch (e) {
      // ignore: avoid_print
      print('Error selecting location: $e');
    }
  }

  Widget _noteSlide({
    required bool visible,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hint,
    required VoidCallback onClear,
    required VoidCallback onSubmitNext,
  }) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: visible
          ? Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: focusNode.hasFocus
                        ? AppTheme.primaryBlue.withOpacity(0.35)
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Icon(Icons.edit_note, color: Colors.grey[600], size: 24),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => onSubmitNext(),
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
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 14,
                          ),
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
                        icon: Icon(
                          Icons.clear,
                          color: Colors.grey[600],
                          size: 20,
                        ),
                        onPressed: onClear,
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }

  void _goNext() {
    if (!_canContinue) return;

    Navigator.pushNamed(
      context,
      '/route_preview',
      arguments: _buildOrderArguments(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showingResults = _searchResults.isNotEmpty || _isSearching;

    // ✅ Continue should show when everything is valid AND not searching
    final showContinue =
        _canShowContinue && !_isSearching && _searchResults.isEmpty;

    return WillPopScope(
      onWillPop: () async {
        if (showingResults) {
          _pickupFocusNode.unfocus();
          _destinationFocusNode.unfocus();
          _pickupNoteFocusNode.unfocus();
          _destinationNoteFocusNode.unfocus();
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
            icon: const Icon(Icons.close, color: Colors.black87, size: 28),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'Your route',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w400,
              color: Colors.black87,
            ),
          ),
        ),
        body: Column(
          children: [
            // Inputs
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                children: [
                  // Pickup
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _pickupFocusNode.hasFocus
                            ? AppTheme.primaryBlue.withOpacity(0.5)
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 16),
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            border: Border.all(
                              color: AppTheme.primaryBlue,
                              width: 4,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _pickupController,
                            focusNode: _pickupFocusNode,
                            decoration: InputDecoration(
                              hintText: _isLoadingLocation
                                  ? 'Getting your location...'
                                  : 'Choose start location',
                              hintStyle: TextStyle(
                                color: Colors.grey[600],
                                fontSize: 16,
                                fontWeight: FontWeight.w400,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.adjust,
                            color: AppTheme.primaryBlue,
                            size: 20,
                          ),
                          tooltip: 'Select on map',
                          onPressed: () => _openMapPicker(true),
                        ),
                        if (_pickupController.text.isNotEmpty)
                          IconButton(
                            icon: Icon(
                              Icons.clear,
                              color: Colors.grey[600],
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                _pickupController.clear();
                                _pickupLatLng = null;
                                _pickupNoteController.clear();
                                _showPickupNote = false;
                                _estimatedDistance = null;

                                _activeSearchField = _ActiveSearchField.none;
                                _searchResults = [];
                                _isSearching = false;
                              });
                            },
                          ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),

                  _noteSlide(
                    visible: _showPickupNote,
                    controller: _pickupNoteController,
                    focusNode: _pickupNoteFocusNode,
                    hint: 'Pickup notes (building, floor, unit...)',
                    onClear: () =>
                        setState(() => _pickupNoteController.clear()),
                    onSubmitNext: () => _destinationFocusNode.requestFocus(),
                  ),

                  const SizedBox(height: 8),

                  // Destination
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _destinationFocusNode.hasFocus
                            ? AppTheme.primaryBlue.withOpacity(0.5)
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 16),
                        Icon(Icons.search, color: Colors.grey[600], size: 24),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _destinationController,
                            focusNode: _destinationFocusNode,
                            decoration: InputDecoration(
                              hintText: 'Dropoff location',
                              hintStyle: TextStyle(
                                color: Colors.grey[600],
                                fontSize: 16,
                                fontWeight: FontWeight.w400,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.adjust,
                            color: AppTheme.primaryBlue,
                            size: 20,
                          ),
                          tooltip: 'Select on map',
                          onPressed: () => _openMapPicker(false),
                        ),
                        if (_destinationController.text.isNotEmpty)
                          IconButton(
                            icon: Icon(
                              Icons.clear,
                              color: Colors.grey[600],
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                _destinationController.clear();
                                _destinationLatLng = null;
                                _destinationNoteController.clear();
                                _showDestinationNote = false;
                                _estimatedDistance = null;

                                _activeSearchField = _ActiveSearchField.none;
                                _searchResults = [];
                                _isSearching = false;
                              });
                            },
                          ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),

                  _noteSlide(
                    visible: _showDestinationNote,
                    controller: _destinationNoteController,
                    focusNode: _destinationNoteFocusNode,
                    hint: 'Destination notes (building, floor, unit...)',
                    onClear: () =>
                        setState(() => _destinationNoteController.clear()),
                    onSubmitNext: () {
                      _destinationNoteFocusNode.unfocus();
                      if (_pickupLatLng != null && _destinationLatLng != null) {
                        _calculateRouteAndDistance();
                      }
                    },
                  ),
                ],
              ),
            ),

            // Results / empty
            Expanded(
              child: showingResults
                  ? (_isSearching
                        ? const _ShimmerListPlaceholder()
                        : ListView.builder(
                            padding: EdgeInsets.zero,
                            itemCount: _searchResults.length + 1,
                            itemBuilder: (context, index) {
                              // Current location item
                              if (index == _searchResults.length) {
                                return Column(
                                  children: [
                                    Divider(height: 1, color: Colors.grey[300]),
                                    ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 8,
                                          ),
                                      leading: Container(
                                        width: 40,
                                        height: 40,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFF5F5F5),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.my_location,
                                          color: Colors.black87,
                                          size: 20,
                                        ),
                                      ),
                                      title: Text(
                                        _currentLocationName ??
                                            'Current location',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w400,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      onTap: _isPickupFieldActive
                                          ? () => _getCurrentLocation()
                                          : null,
                                    ),
                                  ],
                                );
                              }

                              final result = _searchResults[index];
                              final name =
                                  result['description'] as String? ?? 'Unknown';
                              final mainText =
                                  result['structured_formatting']?['main_text']
                                      as String? ??
                                  name;
                              final secondaryText =
                                  result['structured_formatting']?['secondary_text']
                                      as String?;

                              IconData iconData = Icons.location_on_outlined;
                              if (name.toLowerCase().contains('airport')) {
                                iconData = Icons.flight_outlined;
                              } else if (name.toLowerCase().contains('bus')) {
                                iconData = Icons.shopping_bag_outlined;
                              }

                              return Column(
                                children: [
                                  if (index > 0)
                                    Divider(height: 1, color: Colors.grey[300]),
                                  ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    leading: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFF5F5F5),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        iconData,
                                        color: Colors.black87,
                                        size: 20,
                                      ),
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
                                    onTap: () => _selectLocation(
                                      result,
                                      _isPickupFieldActive,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ))
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: _isLoadingLocation
                            ? const _ShimmerListPlaceholder(count: 3)
                            : const SizedBox.shrink(),
                      ),
                    ),
            ),

            // Bottom Continue button (slide/fade)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) {
                final slide =
                    Tween<Offset>(
                      begin: const Offset(0, 0.12),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    );
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: (showContinue)
                  ? Container(
                      key: const ValueKey('continue-btn'),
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
                        child: SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _canContinue ? _goNext : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryBlue,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              disabledBackgroundColor: AppTheme.primaryBlue
                                  .withOpacity(0.55),
                              disabledForegroundColor: Colors.white.withOpacity(
                                0.9,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              _estimatedDistance == null
                                  ? 'Continue • ... km'
                                  : 'Continue • ${_estimatedDistance!.toStringAsFixed(1)} km',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

// Simple shimmer-style list placeholder (no external deps)
// ✅ Now only shows icon + text shimmer (not full card)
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

    _animation = Tween<double>(
      begin: 0.35,
      end: 0.9,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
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

class _ManualLocationPickerPage extends StatefulWidget {
  final String title;
  final double? initialLatitude;
  final double? initialLongitude;

  const _ManualLocationPickerPage({
    required this.title,
    this.initialLatitude,
    this.initialLongitude,
  });

  @override
  State<_ManualLocationPickerPage> createState() =>
      _ManualLocationPickerPageState();
}

class _ManualLocationPickerPageState extends State<_ManualLocationPickerPage> {
  static const LatLng _fallbackCenter = LatLng(-6.7924, 39.2083);
  LatLng? _selected;

  @override
  void initState() {
    super.initState();
    if (widget.initialLatitude != null && widget.initialLongitude != null) {
      _selected = LatLng(widget.initialLatitude!, widget.initialLongitude!);
    }
  }

  Future<void> _confirmSelection() async {
    final selected = _selected;
    if (selected == null) return;

    String resolvedName = '';
    try {
      resolvedName =
          (await MapService.reverseGeocode(
            selected.latitude,
            selected.longitude,
          ))?.trim() ??
          '';
    } catch (_) {}

    if (!mounted) return;
    Navigator.pop(context, {
      'latitude': selected.latitude,
      'longitude': selected.longitude,
      'name': resolvedName,
    });
  }

  @override
  Widget build(BuildContext context) {
    final center = _selected ?? _fallbackCenter;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: center, zoom: 15),
            myLocationEnabled: true,
            myLocationButtonEnabled: true,
            onTap: (latLng) => setState(() => _selected = latLng),
            markers: _selected == null
                ? {}
                : {
                    Marker(
                      markerId: const MarkerId('manual_selected_location'),
                      position: _selected!,
                    ),
                  },
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              child: ElevatedButton(
                onPressed: _selected == null ? null : _confirmSelection,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Confirm location'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
