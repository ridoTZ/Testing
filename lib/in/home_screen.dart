import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:sliding_up_panel/sliding_up_panel.dart';
import 'package:geolocator/geolocator.dart' as geolocator;
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../provider/language_provider.dart';
import '../provider/map_provider.dart';
import '../theme.dart';
import 'auth/auth_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Map state persistence logic (like _lastZoom, _lastCenter, and _saveMapState) is REMOVED.

  final PanelController _panelController = PanelController();
  GoogleMapController? _mapController;
  geolocator.Position? _currentPosition;
  bool _isLoadingLocation = true;
  StreamSubscription<geolocator.Position>? _positionStreamSubscription;
  double _heading = 0.0;

  // User profile state
  String _userName = '';
  bool _isLoadingUser = true;

  // Routing states
  LatLng? _selectedEndLocation;
  Set<Polyline> _routePolylines = {};
  Set<Marker> _markers = {};

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final mapProvider = Provider.of<MapProvider>(context, listen: false);
      await mapProvider.loadMapState();
    });
    _getCurrentLocation().then((_) => _startLocationUpdates());
  }

  @override
  void dispose() {
    _positionStreamSubscription?.cancel();
    super.dispose();
  }

  // Load user profile
  Future<void> _loadUserProfile() async {
    try {
      final authService = Provider.of<AuthService>(context, listen: false);
      final profile = await authService.getUserProfile();
      
      setState(() {
        _userName = profile?['full_name'] ?? 'Guest';
        _isLoadingUser = false;
      });
    } catch (e) {
      setState(() {
        _userName = 'Guest';
        _isLoadingUser = false;
      });
    }
  }

  // Get current location
  Future<void> _getCurrentLocation() async {
    try {
      setState(() => _isLoadingLocation = true);

      // Check if location services are enabled
      bool serviceEnabled =
          await geolocator.Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() => _isLoadingLocation = false);
        return;
      }

      // Check location permissions
      geolocator.LocationPermission permission =
          await geolocator.Geolocator.checkPermission();
      if (permission == geolocator.LocationPermission.denied) {
        permission = await geolocator.Geolocator.requestPermission();
        if (permission == geolocator.LocationPermission.denied) {
          setState(() => _isLoadingLocation = false);
          return;
        }
      }

      if (permission == geolocator.LocationPermission.deniedForever) {
        setState(() => _isLoadingLocation = false);
        return;
      }

      // Get current position
      geolocator.Position position =
          await geolocator.Geolocator.getCurrentPosition(
            desiredAccuracy: geolocator.LocationAccuracy.high,
          );

      setState(() {
        _currentPosition = position;
        _isLoadingLocation = false;
      });

      // Update map camera to current location with higher zoom
      if (_currentPosition != null) {
        _mapController?.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(
                _currentPosition!.latitude,
                _currentPosition!.longitude,
              ),
              zoom: 17,
            ),
          ),
        );
        // Persist map state in provider
        final mapProvider = Provider.of<MapProvider>(context, listen: false);
        mapProvider.setMapState(
          17,
          LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
        );
      }
    } catch (e) {
      print('Error getting location: $e');
      setState(() => _isLoadingLocation = false);
    }
  }

  // Start continuous location updates
  void _startLocationUpdates() {
    _positionStreamSubscription =
        geolocator.Geolocator.getPositionStream(
          locationSettings: const geolocator.LocationSettings(
            accuracy: geolocator.LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen((geolocator.Position position) {
          setState(() {
            _currentPosition = position;
            if (position.heading.isFinite && position.heading >= 0) {
              _heading = position.heading;
            }
          });

          // Update markers for current location
          _updateMarkers();
        });
  }

  void _updateMarkers() {
    final markers = <Marker>{};
    if (_currentPosition != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('current'),
          position: LatLng(
            _currentPosition!.latitude,
            _currentPosition!.longitude,
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueAzure,
          ),
        ),
      );
    }
    if (_selectedEndLocation != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: _selectedEndLocation!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      );
    }
    setState(() {
      _markers = markers;
    });
  }

  // Get time-based greeting
  String _getTimeBasedGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good Morning';
    } else if (hour < 18) {
      return 'Good Afternoon';
    } else {
      return 'Good Evening';
    }
  }

  @override
  Widget build(BuildContext context) {
    final languageProvider = Provider.of<LanguageProvider>(context);
    final mapProvider = Provider.of<MapProvider>(context);

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: Stack(
        children: [
          SlidingUpPanel(
            controller: _panelController,
            minHeight: 280,
            maxHeight: MediaQuery.of(context).size.height * 0.5,
            parallaxEnabled: true,
            parallaxOffset: 0.5,

            // The widget that stays behind the sliding panel.
            // FlutterMap widget
            body: GoogleMap(
              mapType: MapType.normal,
              myLocationEnabled: true,
              zoomControlsEnabled: false,
              compassEnabled: false,
              initialCameraPosition: CameraPosition(
                target: _currentPosition != null
                    ? LatLng(
                        _currentPosition!.latitude,
                        _currentPosition!.longitude,
                      )
                    : mapProvider.center,
                zoom: _currentPosition != null ? 17 : mapProvider.zoom,
              ),
              markers: _markers,
              polylines: _routePolylines,
              onMapCreated: (controller) {
                _mapController = controller;
                _updateMarkers();
                if (_currentPosition != null) {
                  controller.animateCamera(
                    CameraUpdate.newLatLngZoom(
                      LatLng(
                        _currentPosition!.latitude,
                        _currentPosition!.longitude,
                      ),
                      17,
                    ),
                  );
                }
              },
              onCameraIdle: () async {
                if (_mapController != null) {
                  final pos = await _mapController!.getVisibleRegion();
                  mapProvider.setMapState(
                    mapProvider.zoom,
                    LatLng(
                      (pos.northeast.latitude + pos.southwest.latitude) / 2,
                      (pos.northeast.longitude + pos.southwest.longitude) / 2,
                    ),
                  );
                }
              },
              onCameraMove: (position) {
                mapProvider.setMapState(position.zoom, position.target);
              },
            ),

            // The content of the sliding panel
            panelBuilder: (scrollController) =>
                _buildSlidingPanel(scrollController, languageProvider),

            // The rounded corners for the sliding panel
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24.0),
              topRight: Radius.circular(24.0),
            ),
          ),

          // Current location button
          Positioned(
            right: 16,
            bottom: 300,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 8,
                    spreadRadius: 0,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _getCurrentLocation,
                  borderRadius: BorderRadius.circular(24),
                  child: Center(
                    child: _isLoadingLocation
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.primaryBlue,
                            ),
                          )
                        : const Icon(
                            Icons.my_location,
                            color: AppTheme.primaryBlue,
                            size: 22,
                          ),
                  ),
                ),
              ),
            ),
          ),

          // Compass widget
          Positioned(
            top: 100,
            right: 16,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 8,
                    spreadRadius: 0,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: Transform.rotate(
                  angle:
                      (_heading * 3.14159) / 180, // Convert degrees to radians
                  child: const Icon(
                    Icons.navigation,
                    color: AppTheme.primaryBlue,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // This widget builds the content inside the sliding panel
  Widget _buildSlidingPanel(
    ScrollController scrollController,
    LanguageProvider languageProvider,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(24.0),
          topRight: Radius.circular(24.0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle for the panel
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12.0, bottom: 20.0),
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          // Welcome heading
          Padding(
            padding: const EdgeInsets.fromLTRB(20.0, 0, 20.0, 16.0),
            child: _isLoadingUser
                ? const ShimmerText()
                : Text(
                    '${_getTimeBasedGreeting()} ${_userName}',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey[900],
                      height: 1.2,
                      letterSpacing: -0.5,
                    ),
                  ),
          ),

          // Service Cards
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20.0),
            child: Row(
              children: [
                Expanded(
                  child: _ServiceCard(
                    onTap: () {
                      Navigator.pushNamed(context, '/location_selection');
                    },
                    icon: Icons.add_circle_outline,
                    title: 'home.create_order'.tr(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ServiceCard(
                    onTap: () {
                      Navigator.pushNamed(context, '/track_order');
                    },
                    icon: Icons.location_on_outlined,
                    title: 'home.track_order'.tr(),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Search Bar - Simple navigation button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20.0),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  // This is the ONLY CHANGE: Use Navigator.pushNamed with the specified route.
                  Navigator.pushNamed(context, '/create_order_step_one');
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: Colors.grey[800], size: 24),
                      const SizedBox(width: 12),
                      Text(
                        'Search locations...',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.grey[600],
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// Shimmer effect for loading state
class ShimmerText extends StatelessWidget {
  const ShimmerText({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      width: 200,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.grey.shade300,
            Colors.grey.shade100,
            Colors.grey.shade300,
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

// Modern Service Card Widget
class _ServiceCard extends StatefulWidget {
  final VoidCallback onTap;
  final IconData icon;
  final String title;

  const _ServiceCard({
    required this.onTap,
    required this.icon,
    required this.title,
  });

  @override
  State<_ServiceCard> createState() => _ServiceCardState();
}

class _ServiceCardState extends State<_ServiceCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovered) {
          setState(() {
            _isHovered = hovered;
          });
        },
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 120,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _isHovered ? AppTheme.primaryBlue : Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _isHovered ? AppTheme.primaryBlue : Colors.grey[200]!,
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _isHovered ? Colors.white : Colors.grey[900],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  widget.icon,
                  color: _isHovered ? AppTheme.primaryBlue : Colors.white,
                  size: 20,
                ),
              ),
              const Spacer(),
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: _isHovered ? Colors.white : Colors.grey[900],
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}