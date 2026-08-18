import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';
import 'dart:ui' as ui;

import '../../theme.dart';
import '../service/order_send_service.dart';
import '../service/map_service.dart'; // Ensure MapService is available

class TrackOrderPage extends StatefulWidget {
  const TrackOrderPage({super.key});

  @override
  State<TrackOrderPage> createState() => _TrackOrderPageState();
}

class _TrackOrderPageState extends State<TrackOrderPage> {
  final OrderSendService _orderService = OrderSendService();

  // State
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _orderData;
  Map<String, dynamic>? _truckData;
  bool _isPaid = false;
  List<_OrderOption> _orderOptions = [];
  String? _selectedOrderId;
  bool _isLoadingOrders = true;
  final TextEditingController _orderSearchController = TextEditingController();
  String _orderSearchQuery = '';

  // Map State
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  BitmapDescriptor? _pickupIcon;
  BitmapDescriptor? _deliveryIcon;
  BitmapDescriptor? _truckIcon;
  Timer? _routeAnimationTimer;

  // Timer for refreshing truck location
  Timer? _refreshTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadAvailableOrders();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _routeAnimationTimer?.cancel();
    _mapController?.dispose();
    _orderSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadAvailableOrders() async {
    await _loadMarkerIcons();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      setState(() {
        _isLoadingOrders = false;
        _errorMessage = 'No user logged in';
      });
      return;
    }

    try {
      final ordersData = await _orderService.getCustomerOrders(userId);
      final options = ordersData
          .map((data) => _OrderOption.fromData(data))
          .where((option) => option.id.isNotEmpty)
          .toList();

      final args =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final initialOrderId = args?['order_id'] as String?;
      final selectedId = initialOrderId;

      if (mounted) {
        setState(() {
          _orderOptions = options;
          _selectedOrderId = selectedId;
          _isLoadingOrders = false;
        });
      }

      if (selectedId != null) {
        await _loadOrder(selectedId);
      } else if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingOrders = false;
          _isLoading = false;
          _errorMessage = 'Failed to load orders: $e';
        });
      }
    }
  }

  Future<void> _loadOrder(String orderId) async {
    if (orderId.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'No order ID provided';
      });
      return;
    }

    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _markers = {};
        _polylines = {};
      });
      _routeAnimationTimer?.cancel();

      // Fetch Order
      final order = await _orderService.getOrder(orderId);
      if (order == null) {
        throw Exception('Order not found');
      }

      final paymentStatus = (order['payment_status'] as String? ?? 'pending')
          .toLowerCase();
      final isPaid = paymentStatus == 'paid' || paymentStatus == 'verified';

      // Fetch Truck if assigned
      Map<String, dynamic>? truck;
      if (order['truck_id'] != null) {
        final truckResponse = await Supabase.instance.client
            .from('trucks')
            .select()
            .eq('id', order['truck_id'])
            .single();
        truck = truckResponse;
      }

      if (mounted) {
        setState(() {
          _orderData = order;
          _truckData = truck;
          _isPaid = isPaid;
          _isLoading = false;
        });

        // If trackable status, load map data
        if (isPaid && _isTrackableStatus(order['fulfillment_status'])) {
          _loadMapData();
          // Start refresh timer
          _refreshTimer?.cancel();
          _refreshTimer = Timer.periodic(
            const Duration(seconds: 30),
            (_) => _refreshTruckLocation(),
          );
        } else {
          _refreshTimer?.cancel();
        }

        // Check for auto-cancellation (after 24h)
        if ((order['fulfillment_status'] as String? ?? '') == 'pending_owner') {
          final createdAtStr = order['created_at'];
          if (createdAtStr != null) {
            final createdAt = DateTime.parse(createdAtStr);
            final now = DateTime.now();
            final difference = now.difference(createdAt);

            if (difference.inHours >= 24) {
              _autoCancelOrder(orderId);
            }
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load order: $e';
        });
      }
    }
  }

  Future<void> _handleOrderSelection(String? orderId) async {
    if (orderId == null || orderId.isEmpty) return;
    setState(() {
      _selectedOrderId = orderId;
    });
    await _loadOrder(orderId);
  }

  List<_OrderOption> get _filteredOrders {
    final query = _orderSearchQuery.trim().toLowerCase();
    if (query.isEmpty) return _orderOptions;
    return _orderOptions.where((order) {
      return order.orderNumber.toLowerCase().contains(query) ||
          order.id.toLowerCase().contains(query) ||
          order.pickup.toLowerCase().contains(query) ||
          order.dropoff.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _autoCancelOrder(String orderId) async {
    try {
      print('Auto-cancelling order: $orderId');
      final success = await _orderService.cancelOrder(orderId);
      if (success && mounted) {
        // Refresh order data
        final updatedOrder = await _orderService.getOrder(orderId);
        if (updatedOrder != null) {
          setState(() {
            _orderData = updatedOrder;
          });
        }
      }
    } catch (e) {
      print('Failed to auto-cancel order: $e');
    }
  }

  Future<void> _refreshTruckLocation() async {
    if (_truckData == null) return;
    try {
      final truckResponse = await Supabase.instance.client
          .from('trucks')
          .select()
          .eq('id', _truckData!['id'])
          .single();

      if (mounted) {
        setState(() {
          _truckData = truckResponse;
        });
        await _updateMarkers();
        await _loadTruckToPickupRoute();
      }
    } catch (e) {
      print('Error refreshing truck location: $e');
    }
  }

  bool _isTrackableStatus(String? fulfillmentStatus) {
    const trackable = {
      'pickup_scheduled',
      'arrived_pickup',
      'loading',
      'picked_up',
      'in_transit',
      'arrived_destination',
      'offloading',
      'delivered',
    };
    return trackable.contains((fulfillmentStatus ?? '').toLowerCase());
  }

  String _displayStatus(Map<String, dynamic> order) {
    final fulfillment =
        (order['fulfillment_status'] as String? ?? 'pending_owner')
            .toLowerCase();
    final owner = (order['owner_confirmation_status'] as String? ?? 'pending')
        .toLowerCase();

    if (fulfillment == 'cancelled') return 'Cancelled';
    if (owner == 'rejected' || fulfillment == 'rejected') return 'Rejected';
    if (fulfillment == 'delivered') return 'Delivered';
    if ({
      'picked_up',
      'in_transit',
      'arrived_destination',
      'offloading',
    }.contains(fulfillment)) {
      return 'In Transit';
    }
    if (fulfillment == 'confirmed_unpaid') return 'Confirmed';
    return 'Pending';
  }

  Future<void> _loadMapData() async {
    if (_orderData == null) return;

    // Create Markers
    await _updateMarkers();
    await _loadTruckToPickupRoute();

    // Create Route Polyline
    try {
      if (_orderData!['pickup_latitude'] != null &&
          _orderData!['destination_latitude'] != null) {
        final start = LatLng(
          _orderData!['pickup_latitude'],
          _orderData!['pickup_longitude'],
        );
        final end = LatLng(
          _orderData!['destination_latitude'],
          _orderData!['destination_longitude'],
        );

        final routeData = await MapService.getRoute(start, end);
        if (routeData['polyline'] != null) {
          final points = await MapService.decodePolyline(routeData['polyline']);
          if (mounted) {
            _animateRoute(points);
          }
        }
      }
    } catch (e) {
      print('Error loading route: $e');
    }
  }

  Future<void> _updateMarkers() async {
    if (_pickupIcon == null || _deliveryIcon == null || _truckIcon == null) {
      await _loadMarkerIcons();
    }
    if (!mounted) return;
    Set<Marker> newMarkers = {};

    // Pickup
    if (_orderData!['pickup_latitude'] != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('pickup'),
          position: LatLng(
            _orderData!['pickup_latitude'],
            _orderData!['pickup_longitude'],
          ),
          icon: _pickupIcon ?? BitmapDescriptor.defaultMarker,
          infoWindow: const InfoWindow(title: 'Pickup'),
        ),
      );
    }

    // Destination
    if (_orderData!['destination_latitude'] != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: LatLng(
            _orderData!['destination_latitude'],
            _orderData!['destination_longitude'],
          ),
          icon: _deliveryIcon ?? BitmapDescriptor.defaultMarker,
          infoWindow: const InfoWindow(title: 'Destination'),
        ),
      );
    }

    // Truck
    if (_truckData != null && _truckData!['latitude'] != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('truck'),
          position: LatLng(_truckData!['latitude'], _truckData!['longitude']),
          icon: _truckIcon ?? BitmapDescriptor.defaultMarker,
          infoWindow: InfoWindow(
            title: 'Truck',
            snippet: _truckData!['registration'],
          ),
        ),
      );
    }

    setState(() {
      _markers = newMarkers;
    });
    _fitMapToMarkers();
  }

  Future<void> _loadMarkerIcons() async {
    if (_pickupIcon != null && _deliveryIcon != null && _truckIcon != null) {
      return;
    }
    _pickupIcon = await _createEmojiMarker('📦');
    _deliveryIcon = await _createEmojiMarker('🏠');
    _truckIcon = await _createEmojiMarker('🚚');
  }

  Future<BitmapDescriptor> _createEmojiMarker(String emoji) async {
    const double size = 96;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final textPainter = TextPainter(
      text: TextSpan(text: emoji, style: const TextStyle(fontSize: 64)),
      textDirection: ui.TextDirection.ltr,
    )..layout();

    final offset = Offset(
      (size - textPainter.width) / 2,
      (size - textPainter.height) / 2,
    );
    textPainter.paint(canvas, offset);

    final image = await recorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(byteData!.buffer.asUint8List());
  }

  void _animateRoute(List<LatLng> points) {
    _routeAnimationTimer?.cancel();
    if (points.isEmpty) return;
    final animated = <LatLng>[];
    var index = 0;

    _routeAnimationTimer = Timer.periodic(const Duration(milliseconds: 40), (
      timer,
    ) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (index >= points.length) {
        timer.cancel();
        _fitMapToMarkers();
        return;
      }
      animated.add(points[index]);
      index += 1;
      setState(() {
        _polylines = {
          ..._polylines.where(
            (polyline) => polyline.polylineId.value != 'route',
          ),
          Polyline(
            polylineId: const PolylineId('route'),
            points: List<LatLng>.from(animated),
            color: AppTheme.primaryBlue,
            width: 6,
          ),
        };
      });
    });
  }

  Future<void> _loadTruckToPickupRoute() async {
    if (_orderData == null || _truckData == null) return;
    if (_truckData!['latitude'] == null || _truckData!['longitude'] == null) {
      return;
    }
    if (_orderData!['pickup_latitude'] == null ||
        _orderData!['pickup_longitude'] == null) {
      return;
    }

    try {
      final truck = LatLng(_truckData!['latitude'], _truckData!['longitude']);
      final pickup = LatLng(
        _orderData!['pickup_latitude'],
        _orderData!['pickup_longitude'],
      );
      final routeData = await MapService.getRoute(truck, pickup);
      if (routeData['polyline'] != null) {
        final points = await MapService.decodePolyline(routeData['polyline']);
        if (!mounted) return;
        setState(() {
          _polylines = {
            ..._polylines.where(
              (polyline) => polyline.polylineId.value != 'truck_to_pickup',
            ),
            Polyline(
              polylineId: const PolylineId('truck_to_pickup'),
              points: points,
              color: Colors.green,
              width: 5,
            ),
          };
        });
      }
    } catch (e) {
      print('Error loading truck route: $e');
    }
  }

  void _fitMapToMarkers() {
    if (_mapController == null || _markers.isEmpty) return;
    final positions = _markers.map((marker) => marker.position).toList();
    final bounds = _buildLatLngBounds(positions);
    _mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
  }

  LatLngBounds _buildLatLngBounds(List<LatLng> points) {
    double? minLat;
    double? maxLat;
    double? minLng;
    double? maxLng;

    for (final point in points) {
      if (minLat == null || point.latitude < minLat) minLat = point.latitude;
      if (maxLat == null || point.latitude > maxLat) maxLat = point.latitude;
      if (minLng == null || point.longitude < minLng) minLng = point.longitude;
      if (maxLng == null || point.longitude > maxLng) maxLng = point.longitude;
    }

    return LatLngBounds(
      southwest: LatLng(minLat ?? 0, minLng ?? 0),
      northeast: LatLng(maxLat ?? 0, maxLng ?? 0),
    );
  }

  void _expandMap() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _FullScreenMap(
          markers: _markers,
          polylines: _polylines,
          initialPosition: _markers.isNotEmpty
              ? _markers.first.position
              : const LatLng(0, 0),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isGuestUser = Supabase.instance.client.auth.currentUser == null;

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppTheme.surfaceColor,
        title: Text(
          'track_order.title'.tr(),
          style: const TextStyle(color: AppTheme.primaryTextColor),
        ),
        elevation: 0,
        leading: const BackButton(color: AppTheme.primaryTextColor),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppTheme.primaryTextColor),
            onPressed: () {
              final orderId = _selectedOrderId;
              if (orderId != null) {
                _loadOrder(orderId);
              } else {
                _loadAvailableOrders();
              }
            },
          ),
        ],
      ),
      body: isGuestUser
          ? _buildGuestLoginPrompt()
          : _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryBlue),
            )
          : _errorMessage != null
          ? Center(child: Text(_errorMessage!))
          : _buildContent(),
    );
  }

  Widget _buildGuestLoginPrompt() {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.lock_outline,
                size: 64,
                color: AppTheme.primaryBlue,
              ),
              const SizedBox(height: 16),
              const Text(
                'Track Order is available for logged in users only.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'You are guest, please log in',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.secondaryTextColor,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pushNamed(context, '/login');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Log in'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_orderData == null) {
      return _buildOrderSelector();
    }

    final status = _displayStatus(_orderData!);
    final isTrackable =
        _isPaid && _isTrackableStatus(_orderData!['fulfillment_status']);

    return Column(
      children: [
        // Status Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          color: AppTheme.surfaceColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Order #${_orderData!['order_number']}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryTextColor,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryBlue,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (!isTrackable)
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.hourglass_empty,
                    size: 64,
                    color: AppTheme.secondaryTextColor.withOpacity(0.5),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _isPaid
                        ? 'track_order.waiting_for_owner'.tr()
                        : 'track_order.payment_required'.tr(),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: Text(
                      _isPaid
                          ? 'track_order.pending_tracking_message'.tr()
                          : 'track_order.payment_required_message'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.secondaryTextColor.withOpacity(0.8),
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: Stack(
              children: [
                GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: _markers.isNotEmpty
                        ? _markers.first.position
                        : const LatLng(-1.2921, 36.8219), // Default Nairobi
                    zoom: 12,
                  ),
                  markers: _markers,
                  polylines: _polylines,
                  myLocationEnabled: false,
                  zoomControlsEnabled: false,
                  onMapCreated: (controller) => _mapController = controller,
                ),
                Positioned(
                  bottom: 20,
                  right: 20,
                  child: FloatingActionButton(
                    onPressed: _expandMap,
                    backgroundColor: Colors.white,
                    child: const Icon(
                      Icons.fullscreen,
                      color: AppTheme.primaryTextColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildOrderSelector() {
    if (_isLoadingOrders) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryBlue),
      );
    }

    if (_errorMessage != null) {
      return Center(child: Text(_errorMessage!));
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'track_order.select_order'.tr(),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'track_order.select_prompt'.tr(),
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.secondaryTextColor,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _orderSearchController,
            onChanged: (value) {
              setState(() {
                _orderSearchQuery = value;
              });
            },
            decoration: InputDecoration(
              hintText: 'track_order.search_hint'.tr(),
              prefixIcon: const Icon(Icons.search, color: Colors.grey),
              filled: true,
              fillColor: AppTheme.surfaceColor,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(30),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _filteredOrders.isEmpty
                ? Center(
                    child: Text(
                      'track_order.empty_orders'.tr(),
                      style: const TextStyle(
                        color: AppTheme.secondaryTextColor,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: _filteredOrders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final order = _filteredOrders[index];
                      return ListTile(
                        tileColor: AppTheme.surfaceColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(
                          order.orderNumber,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        subtitle: Text(
                          '${order.pickup} → ${order.dropoff}\n${order.id}',
                          style: const TextStyle(
                            color: AppTheme.secondaryTextColor,
                          ),
                        ),
                        isThreeLine: true,
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: AppTheme.primaryBlue,
                        ),
                        onTap: () => _handleOrderSelection(order.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _FullScreenMap extends StatelessWidget {
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final LatLng initialPosition;

  const _FullScreenMap({
    required this.markers,
    required this.polylines,
    required this.initialPosition,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: initialPosition,
              zoom: 12,
            ),
            markers: markers,
            polylines: polylines,
            myLocationEnabled: true,
          ),
          Positioned(
            top: 40,
            left: 20,
            child: FloatingActionButton(
              mini: true,
              backgroundColor: Colors.white,
              child: const Icon(Icons.close, color: Colors.black),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderOption {
  final String id;
  final String orderNumber;
  final String pickup;
  final String dropoff;

  const _OrderOption({
    required this.id,
    required this.orderNumber,
    required this.pickup,
    required this.dropoff,
  });

  factory _OrderOption.fromData(Map<String, dynamic> data) {
    final orderNumber = data['order_number']?.toString();
    final pickup = data['pickup_location']?.toString();
    final dropoff = data['destination_location']?.toString();
    return _OrderOption(
      id: data['id']?.toString() ?? '',
      orderNumber: orderNumber == null || orderNumber.isEmpty
          ? data['id']?.toString() ?? ''
          : orderNumber,
      pickup: pickup == null || pickup.isEmpty ? '-' : pickup,
      dropoff: dropoff == null || dropoff.isEmpty ? '-' : dropoff,
    );
  }
}
