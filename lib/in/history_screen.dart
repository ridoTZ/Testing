import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme.dart';
import 'service/order_send_service.dart';

// --- MODELS ---
enum OrderStatus {
  pending,
  confirmed,
  inTransit,
  delivered,
  rejected,
  cancelled,
}

class OrderHistory {
  final String orderId;
  final String orderNumber;
  final String truckId;
  final String pickupLocation;
  final String dropoffLocation;
  final DateTime date;
  final OrderStatus status;
  final double price;
  final DateTime? expectedDelivery;
  final double distanceKm;
  final String packageType;
  final double weightTons;
  final String? rejectionReason;
  final String? pickupDescription;
  final String? destinationDescription;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final double? destinationLatitude;
  final double? destinationLongitude;
  final String? truckType;

  OrderHistory({
    required this.orderId,
    required this.orderNumber,
    required this.truckId,
    required this.pickupLocation,
    required this.dropoffLocation,
    required this.date,
    required this.status,
    required this.price,
    required this.distanceKm,
    required this.packageType,
    required this.weightTons,
    this.expectedDelivery,
    this.rejectionReason,
    this.pickupDescription,
    this.destinationDescription,
    this.pickupLatitude,
    this.pickupLongitude,
    this.destinationLatitude,
    this.destinationLongitude,
    this.truckType,
  });

  factory OrderHistory.fromData(Map<String, dynamic> data) {
    return OrderHistory(
      orderId: data['id'] ?? '',
      orderNumber: data['order_number'] ?? '',
      truckId: data['truck_id'] ?? '',
      pickupLocation: data['pickup_location'] ?? '',
      dropoffLocation: data['destination_location'] ?? '',
      date: DateTime.parse(
        data['created_at'] ?? DateTime.now().toIso8601String(),
      ),
      status: _deriveStatus(data),
      price: (data['total_amount'] as num?)?.toDouble() ?? 0.0,
      distanceKm: (data['distance_km'] as num?)?.toDouble() ?? 0.0,
      packageType: data['package_type'] ?? '',
      weightTons: (data['weight_tons'] as num?)?.toDouble() ?? 0.0,
      expectedDelivery: data['picked_up_at'] != null
          ? DateTime.parse(data['picked_up_at']).add(const Duration(hours: 1))
          : null,
      rejectionReason: data['reject_reason'] ?? data['rejection_reason'],
      pickupDescription: data['pickup_description'],
      destinationDescription: data['destination_description'],
      pickupLatitude: (data['pickup_latitude'] as num?)?.toDouble(),
      pickupLongitude: (data['pickup_longitude'] as num?)?.toDouble(),
      destinationLatitude: (data['destination_latitude'] as num?)?.toDouble(),
      destinationLongitude: (data['destination_longitude'] as num?)?.toDouble(),
      truckType: data['truck_type']?.toString(),
    );
  }

  static OrderStatus _deriveStatus(Map<String, dynamic> data) {
    final fulfillment =
        (data['fulfillment_status'] as String? ?? 'pending_owner')
            .toLowerCase();
    final owner = (data['owner_confirmation_status'] as String? ?? 'pending')
        .toLowerCase();

    if (fulfillment == 'cancelled') return OrderStatus.cancelled;
    if (owner == 'rejected' || fulfillment == 'rejected') {
      return OrderStatus.rejected;
    }
    if (fulfillment == 'delivered') return OrderStatus.delivered;
    if ({
      'picked_up',
      'in_transit',
      'arrived_destination',
      'offloading',
    }.contains(fulfillment)) {
      return OrderStatus.inTransit;
    }
    if (owner == 'confirmed') return OrderStatus.confirmed;
    return OrderStatus.pending;
  }
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _selectedFilter = 'all';
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  final OrderSendService _orderService = OrderSendService();

  List<OrderHistory> _orders = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _fetchOrders();
  }

  Future<void> _fetchOrders() async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'User not logged in';
        });
        return;
      }

      final ordersData = await _orderService.getCustomerOrders(userId);
      final orders = ordersData
          .map((data) => OrderHistory.fromData(data))
          .toList();

      setState(() {
        _orders = orders;
        _isLoading = false;
      });

      print('✅ Fetched ${orders.length} orders successfully');
    } catch (e) {
      print('❌ Error fetching orders: $e');
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load orders';
      });
    }
  }

  List<OrderHistory> get _filteredOrders {
    List<OrderHistory> filtered = _orders;

    if (_selectedFilter != 'all') {
      filtered = filtered.where((order) {
        switch (_selectedFilter) {
          case 'pending':
            return order.status == OrderStatus.pending;
          case 'confirmed':
            return order.status == OrderStatus.confirmed;
          case 'in_transit':
            return order.status == OrderStatus.inTransit;
          case 'delivered':
            return order.status == OrderStatus.delivered;
          case 'rejected':
            return order.status == OrderStatus.rejected;
          case 'cancelled':
            return order.status == OrderStatus.cancelled;
          default:
            return true;
        }
      }).toList();
    }

    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((order) {
        return order.orderNumber.toLowerCase().contains(
              _searchQuery.toLowerCase(),
            ) ||
            order.pickupLocation.toLowerCase().contains(
              _searchQuery.toLowerCase(),
            ) ||
            order.dropoffLocation.toLowerCase().contains(
              _searchQuery.toLowerCase(),
            );
      }).toList();
    }

    return filtered;
  }

  Future<void> _cancelOrder(OrderHistory order) async {
    final reasonController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surfaceColor,
        title: const Text(
          'Cancel Order',
          style: TextStyle(color: AppTheme.primaryTextColor),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Are you sure you want to cancel this order?',
              style: TextStyle(color: AppTheme.secondaryTextColor),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reasonController,
              decoration: InputDecoration(
                labelText: 'Reason (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                filled: true,
                fillColor: AppTheme.backgroundColor,
              ),
              maxLines: 3,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final success = await _orderService.cancelOrder(order.orderId);

        if (mounted) {
          if (success) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Order cancelled successfully')),
            );
            _fetchOrders();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Failed to cancel order')),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Failed to cancel order: $e')));
        }
      }
    }
  }

  Future<void> _handleReorder(OrderHistory order) async {
    Navigator.pop(context); // Close bottom sheet

    String? truckType = order.truckType;
    if ((truckType == null || truckType.trim().isEmpty) &&
        order.truckId.trim().isNotEmpty) {
      try {
        final truckResponse = await Supabase.instance.client
            .from('trucks')
            .select('truck_type')
            .eq('id', order.truckId)
            .maybeSingle();
        truckType = truckResponse?['truck_type']?.toString();
      } catch (_) {
        // Fallback: let user select truck type manually if lookup fails.
      }
    }

    if (!mounted) return;

    Navigator.pushNamed(
      context,
      '/create_order_step_one',
      arguments: {
        'is_reorder': true,
        'auto_continue_reorder': true,
        'pickup': order.pickupLocation,
        'destination': order.dropoffLocation,
        'pickup_note': order.pickupDescription ?? '',
        'destination_note': order.destinationDescription ?? '',
        'pickup_latitude': order.pickupLatitude,
        'pickup_longitude': order.pickupLongitude,
        'destination_latitude': order.destinationLatitude,
        'destination_longitude': order.destinationLongitude,
        'distance': order.distanceKm,
        'truck_type': truckType,
      },
    );
  }

  Future<Map<String, dynamic>?> _fetchLatestPayment(String orderId) async {
    final response = await Supabase.instance.client
        .from('order_payments')
        .select(
          'payment_reference, control_number_type, payment_status, created_at',
        )
        .eq('order_id', orderId)
        .order('created_at', ascending: false)
        .limit(1);

    if (response.isEmpty) return null;
    return response.first;
  }

  String _controlNumberTypeLabel(String? type) {
    if (type == 'installments') {
      return 'payment.control_number.type_installments'.tr();
    }
    return 'payment.control_number.type_full'.tr();
  }

  String _controlNumberInstructions(String? type) {
    if (type == 'installments') {
      return 'payment.control_number.instructions_installments'.tr();
    }
    return 'payment.control_number.instructions_full'.tr();
  }

  void _copyText(String value, String messageKey) {
    if (value.isEmpty) return;
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messageKey.tr())));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            children: [
              _buildHeader(),
              const SizedBox(height: 20),
              _buildSearchBar(),
              const SizedBox(height: 20),
              Expanded(
                child: _isLoading
                    ? _buildLoadingState()
                    : _errorMessage != null
                    ? _buildErrorState()
                    : _filteredOrders.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.only(top: 8),
                        itemCount: _filteredOrders.length,
                        itemBuilder: (context, index) {
                          return _buildOrderCard(_filteredOrders[index]);
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(
            color: AppTheme.primaryBlue,
            strokeWidth: 3,
          ),
          const SizedBox(height: 16),
          Text(
            'Loading your orders...',
            style: TextStyle(
              fontSize: 14,
              color: AppTheme.secondaryTextColor.withOpacity(0.8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 80,
            color: AppTheme.errorColor.withOpacity(0.3),
          ),
          const SizedBox(height: 16),
          const Text(
            'Failed to load orders',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryTextColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage ?? 'An error occurred',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: AppTheme.secondaryTextColor.withOpacity(0.7),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _fetchOrders,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 20.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          RichText(
            text: const TextSpan(
              style: TextStyle(
                fontSize: 16,
                color: AppTheme.secondaryTextColor,
              ),
              children: [
                TextSpan(text: 'Order '),
                TextSpan(
                  text: 'History',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryTextColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            onChanged: (value) {
              setState(() {
                _searchQuery = value;
              });
            },
            decoration: InputDecoration(
              hintText: 'Search orders...',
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
        ),
        const SizedBox(width: 16),
        GestureDetector(
          onTap: () => _showFilterBottomSheet(context),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceColor,
              borderRadius: BorderRadius.circular(30),
            ),
            child: const Icon(
              Icons.filter_list,
              color: AppTheme.primaryTextColor,
              size: 24,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.inbox_outlined,
          size: 80,
          color: AppTheme.secondaryTextColor.withOpacity(0.3),
        ),
        const SizedBox(height: 24),
        const Text(
          'No orders found',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryTextColor,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _searchQuery.isNotEmpty
              ? 'Try adjusting your search'
              : 'You haven\'t placed any orders yet',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: AppTheme.secondaryTextColor,
          ),
        ),
        const SizedBox(height: 32),
        ElevatedButton(
          onPressed: () {
            Navigator.pushNamed(context, '/create_order_step_one');
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Create Order',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildOrderCard(OrderHistory order) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: AppTheme.surfaceColor,
      child: InkWell(
        onTap: () => _showOrderDetails(order),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    order.orderNumber,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                    ),
                  ),
                  _buildStatusChip(order.status),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: AppTheme.secondaryTextColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.pickupLocation,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.secondaryTextColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(
                    Icons.location_on,
                    size: 16,
                    color: AppTheme.primaryBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.dropoffLocation,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.primaryTextColor,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    DateFormat('MMM dd, yyyy').format(order.date),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.secondaryTextColor,
                    ),
                  ),
                  Text(
                    'Tsh ${NumberFormat('#,###').format(order.price)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryBlue,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(OrderStatus status) {
    Color backgroundColor;
    Color textColor;
    String text;

    switch (status) {
      case OrderStatus.delivered:
        backgroundColor = AppTheme.successColor.withOpacity(0.1);
        textColor = AppTheme.successColor;
        text = 'Delivered';
        break;
      case OrderStatus.inTransit:
        backgroundColor = AppTheme.primaryBlue.withOpacity(0.1);
        textColor = AppTheme.primaryBlue;
        text = 'In Transit';
        break;
      case OrderStatus.confirmed:
        backgroundColor = Colors.green.withOpacity(0.1);
        textColor = Colors.green;
        text = 'Confirmed';
        break;
      case OrderStatus.pending:
        backgroundColor = AppTheme.warningColor.withOpacity(0.1);
        textColor = AppTheme.warningColor;
        text = 'Pending';
        break;
      case OrderStatus.cancelled:
        backgroundColor = AppTheme.errorColor.withOpacity(0.1);
        textColor = AppTheme.errorColor;
        text = 'Cancelled';
        break;
      case OrderStatus.rejected:
        backgroundColor = Colors.red.withOpacity(0.1);
        textColor = Colors.red;
        text = 'Rejected';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  void _showOrderDetails(OrderHistory order) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(top: 8, bottom: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.secondaryTextColor.withOpacity(0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Title
              Text(
                'history.details_title'.tr(),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryTextColor,
                ),
              ),
              const SizedBox(height: 16),
              // Scrollable content
              Flexible(
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildDetailRow(
                        'history.order_number'.tr(),
                        order.orderNumber,
                      ),
                      _buildDetailRow(
                        'history.pickup'.tr(),
                        order.pickupLocation,
                      ),
                      _buildDetailRow(
                        'history.dropoff'.tr(),
                        order.dropoffLocation,
                      ),
                      _buildDetailRow(
                        'history.date'.tr(),
                        DateFormat('MMM dd, yyyy - HH:mm').format(order.date),
                      ),
                      _buildDetailRow(
                        'history.status'.tr(),
                        '',
                        customValue: _buildStatusChip(order.status),
                      ),
                      _buildDetailRow(
                        'history.package_type'.tr(),
                        order.packageType,
                      ),
                      _buildDetailRow(
                        'history.weight'.tr(),
                        '${order.weightTons} ${'history.tons'.tr()}',
                      ),
                      _buildDetailRow(
                        'history.distance'.tr(),
                        '${order.distanceKm.toStringAsFixed(1)} km',
                      ),
                      if (order.expectedDelivery != null)
                        _buildDetailRow(
                          'history.expected_delivery'.tr(),
                          DateFormat(
                            'MMM dd, yyyy - HH:mm a',
                          ).format(order.expectedDelivery!),
                        ),
                      if (order.rejectionReason != null &&
                          order.rejectionReason!.isNotEmpty)
                        _buildDetailRow(
                          'history.rejection_reason'.tr(),
                          order.rejectionReason!,
                        ),
                      _buildDetailRow(
                        'history.price'.tr(),
                        'Tsh ${NumberFormat('#,###').format(order.price)}',
                      ),
                      const SizedBox(height: 16),
                      FutureBuilder<Map<String, dynamic>?>(
                        future: _fetchLatestPayment(order.orderId),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const SizedBox.shrink();
                          }
                          final payment = snapshot.data;
                          if (payment == null) {
                            return const SizedBox.shrink();
                          }
                          final controlNumber =
                              payment['payment_reference']?.toString() ?? '';
                          final controlType = payment['control_number_type']
                              ?.toString();
                          if (controlNumber.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildDetailRow(
                                'history.control_number'.tr(),
                                controlNumber,
                                customValue: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        controlNumber,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.primaryTextColor,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.copy,
                                        color: AppTheme.primaryBlue,
                                      ),
                                      onPressed: () => _copyText(
                                        controlNumber,
                                        'history.control_copied',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _buildDetailRow(
                                'history.control_type'.tr(),
                                _controlNumberTypeLabel(controlType),
                              ),
                              _buildDetailRow(
                                'history.payment_instructions'.tr(),
                                _controlNumberInstructions(controlType),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
              // Button
              SizedBox(
                width: double.infinity,
                height: 56,
                child: _buildConditionalButton(order),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConditionalButton(OrderHistory order) {
    switch (order.status) {
      case OrderStatus.pending:
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.warningColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.warningColor.withOpacity(0.3)),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.hourglass_empty,
                color: AppTheme.warningColor,
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Waiting for confirmation from car owner',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.warningColor,
                  ),
                ),
              ),
            ],
          ),
        );

      case OrderStatus.confirmed:
        return ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
            Navigator.pushNamed(
              context,
              '/payment_methods',
              arguments: {'order_id': order.orderId},
            );
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Pay Now',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        );

      case OrderStatus.inTransit:
        return ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
            Navigator.pushNamed(
              context,
              '/track_order',
              arguments: {'order_id': order.orderId},
            );
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Track Order',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        );

      case OrderStatus.delivered:
        return ElevatedButton(
          onPressed: () => _handleReorder(order),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Reorder',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        );

      case OrderStatus.rejected:
        return ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Close',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        );

      case OrderStatus.cancelled:
        return ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Close',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        );
    }
  }

  Widget _buildDetailRow(String label, String value, {Widget? customValue}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                color: AppTheme.secondaryTextColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                customValue ??
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryTextColor,
                  ),
                  softWrap: true,
                  overflow: TextOverflow.visible,
                ),
          ),
        ],
      ),
    );
  }

  void _showFilterBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.6,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppTheme.secondaryTextColor.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Title
            Text(
              'Filter Orders',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryTextColor,
              ),
            ),
            const SizedBox(height: 16),
            // Scrollable filter options
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildFilterOption('all', 'All Orders'),
                    _buildFilterOption('pending', 'Pending'),
                    _buildFilterOption('confirmed', 'Confirmed'),
                    _buildFilterOption('in_transit', 'In Transit'),
                    _buildFilterOption('delivered', 'Delivered'),
                    _buildFilterOption('rejected', 'Rejected'),
                    _buildFilterOption('cancelled', 'Cancelled'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterOption(String value, String label) {
    final isSelected = _selectedFilter == value;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedFilter = value;
        });
        Navigator.pop(context);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          children: [
            // Round checkbox / Radio look
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? AppTheme.primaryBlue
                      : AppTheme.secondaryTextColor.withOpacity(0.4),
                  width: 2,
                ),
                color: isSelected ? AppTheme.primaryBlue : Colors.transparent,
              ),
              child: isSelected
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected
                    ? AppTheme.primaryTextColor
                    : AppTheme.secondaryTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
