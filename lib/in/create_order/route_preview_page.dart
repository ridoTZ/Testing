import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;

import '../../theme.dart';
import '../service/map_service.dart';

class RoutePreviewPage extends StatefulWidget {
  final Map<String, dynamic> orderData;

  const RoutePreviewPage({Key? key, required this.orderData}) : super(key: key);

  @override
  State<RoutePreviewPage> createState() => _RoutePreviewPageState();
}

class _RoutePreviewPageState extends State<RoutePreviewPage> with SingleTickerProviderStateMixin {
  late GoogleMapController mapController;
  late AnimationController _animationController;
  late Animation<double> _animation;
  
  late LatLng _pickupLatLng;
  late LatLng _destinationLatLng;
  late String _pickupName;
  late String _destinationName;
  late double _distance;
  
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  bool _isLoading = true;
  String? _routeError;

  @override
  void initState() {
    super.initState();
    
    // Initialize animation controller for circular reveal
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 0), // Instant animation
    );
    
    _animation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeInOutCubic,
      ),
    );

    // Extract data from order (null-safe to avoid "Null is not subtype of num")
    _pickupLatLng = LatLng(
      (widget.orderData['pickup_latitude'] as num?)?.toDouble() ?? 0.0,
      (widget.orderData['pickup_longitude'] as num?)?.toDouble() ?? 0.0,
    );
    _destinationLatLng = LatLng(
      (widget.orderData['destination_latitude'] as num?)?.toDouble() ?? 0.0,
      (widget.orderData['destination_longitude'] as num?)?.toDouble() ?? 0.0,
    );
    _pickupName = widget.orderData['pickup'] as String? ?? '';
    _destinationName = widget.orderData['destination'] as String? ?? '';
    _distance = (widget.orderData['distance'] as num?)?.toDouble() ?? 0.0;

    // Start animation immediately (instant)
    _animationController.forward();

    // Load route data
    _loadRouteData();
  }

  Future<void> _loadRouteData() async {
    try {
      final routeData = await MapService.getRoute(_pickupLatLng, _destinationLatLng);
      
      if (routeData['polyline'] != null) {
        final polylinePoints = await MapService.decodePolyline(routeData['polyline']);
        
        setState(() {
          _markers = {
            Marker(
              markerId: const MarkerId('pickup'),
              position: _pickupLatLng,
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
              infoWindow: InfoWindow(
                title: 'Pickup',
                snippet: _pickupName,
              ),
            ),
            Marker(
              markerId: const MarkerId('destination'),
              position: _destinationLatLng,
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
              infoWindow: InfoWindow(
                title: 'Destination',
                snippet: _destinationName,
              ),
            ),
          };
          
          _polylines = {
            Polyline(
              polylineId: const PolylineId('route'),
              points: polylinePoints,
              color: AppTheme.primaryBlue,
              width: 6,
              startCap: Cap.roundCap,
              endCap: Cap.roundCap,
            ),
          };
          
          _isLoading = false;
        });
      } else {
        setState(() {
          _routeError = 'Unable to load route';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _routeError = 'Error loading route: $e';
        _isLoading = false;
      });
    }
  }

  void _onMapCreated(GoogleMapController controller) {
    mapController = controller;
    
    // Move camera to show both points
    _moveCameraToRoute();
  }

  Future<void> _moveCameraToRoute() async {
    if (mapController == null) return;

    // Calculate bounds manually to show both pickup and destination
    final double minLat = min(_pickupLatLng.latitude, _destinationLatLng.latitude);
    final double maxLat = max(_pickupLatLng.latitude, _destinationLatLng.latitude);
    final double minLng = min(_pickupLatLng.longitude, _destinationLatLng.longitude);
    final double maxLng = max(_pickupLatLng.longitude, _destinationLatLng.longitude);
    
    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
    
    await mapController.animateCamera(CameraUpdate.newLatLngBounds(bounds, 100));
  }

  void _goBack() {
    Navigator.pop(context);
  }

  void _goToTruckSelection() {
    Navigator.pushNamed(
      context,
      '/select_truck_type',
      arguments: widget.orderData,
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    // Dispose map controller to prevent frame events
    mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Map View
          GoogleMap(
            onMapCreated: _onMapCreated,
            initialCameraPosition: CameraPosition(
              target: _pickupLatLng,
              zoom: 12,
            ),
            markers: _markers,
            polylines: _polylines,
            mapType: MapType.normal,
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            compassEnabled: false,
            rotateGesturesEnabled: false,
            scrollGesturesEnabled: true,
            tiltGesturesEnabled: false,
            zoomGesturesEnabled: true,
            liteModeEnabled: false,
            buildingsEnabled: true,
            trafficEnabled: false,
            indoorViewEnabled: false,
            mapToolbarEnabled: false,
            padding: EdgeInsets.zero,
          ),

          // Ensure map is visible by removing the black overlay that covers it
          // The circular reveal should only affect the transition, not the final state

          // Circular Reveal Overlay - only during animation
          if (_animation.value < 1.0)
            AnimatedBuilder(
              animation: _animation,
              builder: (context, child) {
                final size = MediaQuery.of(context).size;
                final centerX = size.width / 2;
                final centerY = size.height / 2;
                final maxRadius = sqrt(pow(size.width, 2) + pow(size.height, 2));
                final currentRadius = maxRadius * _animation.value;

                return ClipPath(
                  clipper: _CircleClipper(
                    center: Offset(centerX, centerY),
                    radius: currentRadius,
                  ),
                  child: child,
                );
              },
              child: Container(
                color: Colors.black,
              ),
            ),

          // Top App Bar with Glassmorphism Effect
          Positioned(
            top: 50,
            left: 20,
            right: 20,
            child: SafeArea(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withOpacity(0.3), width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          spreadRadius: 0,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        // Cancel Button
                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: Colors.black,
                            size: 28,
                          ),
                          onPressed: _goBack,
                        ),
                        
                        const Spacer(),
                        
                        // Distance Info
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.3),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: Colors.white.withOpacity(0.5), width: 1),
                          ),
                          child: Text(
                            '${_distance.toStringAsFixed(1)} km',
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        
                        const Spacer(),
                        
                        // Refresh Route Button
                        IconButton(
                          icon: const Icon(
                            Icons.refresh,
                            color: Colors.black,
                            size: 24,
                          ),
                          onPressed: _loadRouteData,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Bottom Continue Button
          Positioned(
            bottom: 40,
            left: 20,
            right: 20,
            child: AnimatedOpacity(
              opacity: _animation.value,
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeInOut,
              child: SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed: _goToTruckSelection,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppTheme.primaryBlue,
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                    shadowColor: Colors.black.withOpacity(0.3),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.arrow_forward, size: 20),
                      const SizedBox(width: 12),
                      const Text(
                        'Continue to Truck Selection',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Loading Overlay
          if (_isLoading)
            Positioned.fill(
              child: Container(
                color: Colors.black.withOpacity(0.5),
                child: const Center(
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 3,
                  ),
                ),
              ),
            ),

          // Error Overlay
          if (_routeError != null)
            Positioned.fill(
              child: Container(
                color: Colors.black.withOpacity(0.7),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.red,
                        size: 48,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _routeError!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _loadRouteData,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryBlue,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CircleClipper extends CustomClipper<Path> {
  final Offset center;
  final double radius;

  _CircleClipper({required this.center, required this.radius});

  @override
  Path getClip(Size size) {
    final path = Path();
    path.addOval(
      Rect.fromCircle(center: center, radius: radius),
    );
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) {
    return true;
  }
}