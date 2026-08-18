import 'package:supabase_flutter/supabase_flutter.dart';

class OrderSendService {
  static const Set<String> _paymentUnlocked = {'paid', 'verified'};
  static const Set<String> _prePickupFulfillment = {
    'pending_owner',
    'confirmed_unpaid',
    'pickup_scheduled',
    'arrived_pickup',
    'loading',
  };

  bool _isValidOwnerTransition(String? from, String to) {
    final current = (from ?? 'pending').toLowerCase();
    if (current == to) return true;
    return (current == 'pending' && (to == 'confirmed' || to == 'rejected'));
  }

  bool _isValidPaymentTransition(String? from, String to) {
    final current = (from ?? 'pending').toLowerCase();
    if (current == to) return true;
    const transitions = {
      'pending': {'initiated'},
      'initiated': {'paid', 'failed'},
      'paid': {'verified', 'refunded'},
      'verified': <String>{},
      'failed': <String>{},
      'cancelled': <String>{},
      'refunded': <String>{},
    };
    return transitions[current]?.contains(to) ?? false;
  }

  bool _isValidFulfillmentTransition(String? from, String to) {
    final current = (from ?? 'pending_owner').toLowerCase();
    if (current == to) return true;

    if (to == 'cancelled') {
      return current != 'picked_up' &&
          current != 'in_transit' &&
          current != 'arrived_destination' &&
          current != 'offloading' &&
          current != 'delivered';
    }

    const transitions = {
      'pending_owner': {'confirmed_unpaid'},
      'confirmed_unpaid': {'pickup_scheduled'},
      'pickup_scheduled': {'arrived_pickup'},
      'arrived_pickup': {'loading'},
      'loading': {'picked_up'},
      'picked_up': {'in_transit'},
      'in_transit': {'arrived_destination'},
      'arrived_destination': {'offloading'},
      'offloading': {'delivered'},
      'delivered': <String>{},
      'rejected': <String>{},
      'cancelled': <String>{},
    };

    return transitions[current]?.contains(to) ?? false;
  }

  String _deriveLegacyStatus({
    required String ownerConfirmationStatus,
    required String fulfillmentStatus,
  }) {
    final owner = ownerConfirmationStatus.toLowerCase();
    final fulfillment = fulfillmentStatus.toLowerCase();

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
    if (owner == 'confirmed') return 'Confirmed';
    return 'Pending';
  }

  /// Create a new order in the database
  /// Returns the created order data including the generated order_number
  Future<Map<String, dynamic>> createOrder({
    required String customerId,
    required String truckId,
    required String truckOwnerId,
    String? truckFirmId,
    required String pickupLocation,
    String? pickupDescription,
    double? pickupLatitude,
    double? pickupLongitude,
    required String destinationLocation,
    String? destinationDescription,
    double? destinationLatitude,
    double? destinationLongitude,
    required double distanceKm,
    required String packageType,
    required double weightTons,
    required double totalAmount,
    Map<String, dynamic>? priceBreakdown,
  }) async {
    try {
      print('📤 Sending order data to database...');

      // Generate Order Number: ORD-YYYYMMDD-XXXX
      final now = DateTime.now();
      final randomSuffix = now.microsecondsSinceEpoch.toString().substring(8);
      final orderNumber =
          'ORD-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-$randomSuffix';

      // Prepare order data matching the DB schema
      final orderData = {
        'order_number': orderNumber,
        'customer_id': customerId,
        'truck_id': truckId,
        'truck_owner_id': truckOwnerId,
        'truck_firm_id': truckFirmId,
        'pickup_location': pickupLocation,
        'pickup_description': pickupDescription,
        'pickup_latitude': pickupLatitude,
        'pickup_longitude': pickupLongitude,
        'destination_location': destinationLocation,
        'destination_description': destinationDescription,
        'destination_latitude': destinationLatitude,
        'destination_longitude': destinationLongitude,
        'distance_km': distanceKm,
        'package_type': packageType,
        'weight_tons': weightTons,
        'total_amount': totalAmount,
        'price_breakdown': priceBreakdown,
        'owner_confirmation_status': 'pending',
        'fulfillment_status': 'pending_owner',
        'status': 'Pending',
        'payment_status': 'pending',
        'truck_released': false,
        // created_at and updated_at are handled by DB
      };

      // Insert into Supabase
      final response = await Supabase.instance.client
          .from('orders')
          .insert(orderData)
          .select()
          .single();

      print('✅ Order created successfully: ${response['order_number']}');
      print('📋 Order ID: ${response['id']}');

      return response;
    } catch (e) {
      print('❌ Error creating order: $e');
      throw Exception('Failed to create order: $e');
    }
  }

  /// Update truck state using truck_state enum values.
  Future<void> updateTruckAvailability(String truckId, bool isAvailable) async {
    try {
      final nextState = isAvailable ? 'available' : 'busy';
      await Supabase.instance.client
          .from('trucks')
          .update({'state': nextState})
          .eq('id', truckId);

      print('✅ Truck state updated: $truckId -> $nextState');
    } catch (e) {
      print('⚠️ Warning: Could not update truck state: $e');
    }
  }

  /// Get order by ID
  Future<Map<String, dynamic>?> getOrder(String orderId) async {
    try {
      final response = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('id', orderId)
          .single();
      return response;
    } catch (e) {
      print('❌ Error fetching order: $e');
      return null;
    }
  }

  /// Get all orders for a customer
  Future<List<Map<String, dynamic>>> getCustomerOrders(
    String customerId,
  ) async {
    try {
      final response = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('customer_id', customerId)
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      print('❌ Error fetching customer orders: $e');
      return [];
    }
  }

  /// Get all orders for a truck owner (orders they need to review)
  Future<List<Map<String, dynamic>>> getTruckOwnerOrders(String ownerId) async {
    try {
      final response = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('truck_owner_id', ownerId)
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      print('❌ Error fetching truck owner orders: $e');
      return [];
    }
  }

  /// Get pending orders for a truck owner (need review)
  Future<List<Map<String, dynamic>>> getPendingOrdersForOwner(
    String ownerId,
  ) async {
    try {
      final response = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('truck_owner_id', ownerId)
          .eq('owner_confirmation_status', 'pending')
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      print('❌ Error fetching pending orders: $e');
      return [];
    }
  }

  /// Truck owner confirms and releases truck for order
  Future<bool> releaseTruck({
    required String orderId,
    required String ownerId,
  }) async {
    try {
      final currentOrder = await getOrder(orderId);
      if (currentOrder == null) return false;
      final currentOwnerStatus =
          (currentOrder['owner_confirmation_status'] as String? ?? 'pending')
              .toLowerCase();

      if (!_isValidOwnerTransition(currentOwnerStatus, 'confirmed')) {
        throw Exception(
          'Invalid owner confirmation transition: $currentOwnerStatus -> confirmed',
        );
      }

      await Supabase.instance.client
          .from('orders')
          .update({
            'truck_released': true,
            'owner_confirmation_status': 'confirmed',
            'owner_confirmed_at': DateTime.now().toIso8601String(),
            'fulfillment_status': 'confirmed_unpaid',
            'status': 'Confirmed',
          })
          .eq('id', orderId)
          .eq('truck_owner_id', ownerId);

      print('✅ Truck released for order: $orderId');
      return true;
    } catch (e) {
      print('❌ Error releasing truck: $e');
      return false;
    }
  }

  /// Truck owner rejects order
  Future<bool> rejectOrder({
    required String orderId,
    required String rejectionReason,
  }) async {
    try {
      final currentOrder = await getOrder(orderId);
      if (currentOrder == null) return false;
      final currentOwnerStatus =
          (currentOrder['owner_confirmation_status'] as String? ?? 'pending')
              .toLowerCase();

      if (!_isValidOwnerTransition(currentOwnerStatus, 'rejected')) {
        throw Exception(
          'Invalid owner confirmation transition: $currentOwnerStatus -> rejected',
        );
      }

      await Supabase.instance.client
          .from('orders')
          .update({
            'owner_confirmation_status': 'rejected',
            'owner_rejected_at': DateTime.now().toIso8601String(),
            'fulfillment_status': 'rejected',
            'status': 'Rejected',
            'reject_reason': rejectionReason,
          })
          .eq('id', orderId);
      print('✅ Order rejected: $orderId');
      return true;
    } catch (e) {
      print('❌ Error rejecting order: $e');
      return false;
    }
  }

  /// Update order status
  Future<bool> updateOrderStatus(String orderId, String newStatus) async {
    try {
      final order = await getOrder(orderId);
      if (order == null) return false;

      final currentOwnerStatus =
          (order['owner_confirmation_status'] as String? ?? 'pending')
              .toLowerCase();
      final currentPaymentStatus =
          (order['payment_status'] as String? ?? 'pending').toLowerCase();
      final currentFulfillment =
          (order['fulfillment_status'] as String? ?? 'pending_owner')
              .toLowerCase();
      final nextFulfillment = newStatus.toLowerCase();

      if (!_isValidFulfillmentTransition(currentFulfillment, nextFulfillment)) {
        throw Exception(
          'Invalid fulfillment transition: $currentFulfillment -> $nextFulfillment',
        );
      }

      if (currentOwnerStatus != 'confirmed' && nextFulfillment != 'cancelled') {
        throw Exception('Owner must confirm before fulfillment can progress');
      }

      if (!_paymentUnlocked.contains(currentPaymentStatus) &&
          !_prePickupFulfillment.contains(nextFulfillment) &&
          nextFulfillment != 'cancelled') {
        throw Exception(
          'Payment must be paid or verified before pickup/transit',
        );
      }

      await Supabase.instance.client
          .from('orders')
          .update({
            'fulfillment_status': nextFulfillment,
            'status': _deriveLegacyStatus(
              ownerConfirmationStatus: currentOwnerStatus,
              fulfillmentStatus: nextFulfillment,
            ),
            if (nextFulfillment == 'picked_up')
              'picked_up_at': DateTime.now().toIso8601String(),
            if (nextFulfillment == 'delivered')
              'delivered_at': DateTime.now().toIso8601String(),
          })
          .eq('id', orderId);
      print('✅ Fulfillment status updated: $orderId -> $nextFulfillment');
      return true;
    } catch (e) {
      print('❌ Error updating fulfillment status: $e');
      return false;
    }
  }

  /// Mark order as picked up
  Future<bool> markAsPickedUp(String orderId) async {
    return updateOrderStatus(orderId, 'picked_up');
  }

  /// Mark order as delivered
  Future<bool> markAsDelivered(String orderId) async {
    return updateOrderStatus(orderId, 'delivered');
  }

  /// Cancel order
  Future<bool> cancelOrder(String orderId) async {
    try {
      // Get order to find truck_id to release it
      final order = await getOrder(orderId);
      if (order != null) {
        final currentFulfillment =
            (order['fulfillment_status'] as String? ?? 'pending_owner')
                .toLowerCase();

        if (!_isValidFulfillmentTransition(currentFulfillment, 'cancelled')) {
          throw Exception(
            'Cancellation not allowed after pickup/responsibility transfer',
          );
        }

        final truckId = order['truck_id'];
        final currentOwnerStatus =
            (order['owner_confirmation_status'] as String? ?? 'pending')
                .toLowerCase();
        final paymentStatus = (order['payment_status'] as String? ?? 'pending')
            .toLowerCase();

        await Supabase.instance.client
            .from('orders')
            .update({
              'fulfillment_status': 'cancelled',
              'status': 'Cancelled',
              'cancel_reason': 'Cancelled by customer',
              if (currentOwnerStatus == 'rejected')
                'status': _deriveLegacyStatus(
                  ownerConfirmationStatus: currentOwnerStatus,
                  fulfillmentStatus: 'cancelled',
                ),
            })
            .eq('id', orderId);

        if (_paymentUnlocked.contains(paymentStatus)) {
          await Supabase.instance.client.from('order_payments').insert({
            'order_id': orderId,
            'payer_id': order['customer_id'],
            'amount': order['total_amount'],
            'payment_method': 'Refund',
            'payment_provider': 'System',
            'payment_status': 'refunded',
            'order_amount': order['total_amount'],
            'remaining_amount': 0,
            'notes': 'Auto refund required due to cancellation',
          });
        }

        // Make truck available again
        await updateTruckAvailability(truckId, true);

        print('✅ Order cancelled: $orderId');
        return true;
      }
      return false;
    } catch (e) {
      print('❌ Error cancelling order: $e');
      return false;
    }
  }

  /// Update payment status
  Future<bool> updatePaymentStatus(String orderId, String paymentStatus) async {
    try {
      final order = await getOrder(orderId);
      if (order == null) return false;
      final currentPaymentStatus =
          (order['payment_status'] as String? ?? 'pending').toLowerCase();
      final nextPaymentStatus = paymentStatus.toLowerCase();

      if (!_isValidPaymentTransition(currentPaymentStatus, nextPaymentStatus)) {
        throw Exception(
          'Invalid payment transition: $currentPaymentStatus -> $nextPaymentStatus',
        );
      }

      await Supabase.instance.client
          .from('orders')
          .update({
            'payment_status': nextPaymentStatus,
            if (nextPaymentStatus == 'paid' || nextPaymentStatus == 'verified')
              'paid_at': DateTime.now().toIso8601String(),
          })
          .eq('id', orderId);
      print('✅ Payment status updated: $orderId -> $nextPaymentStatus');
      return true;
    } catch (e) {
      print('❌ Error updating payment status: $e');
      return false;
    }
  }

  /// Get order statistics for customer
  Future<Map<String, int>> getCustomerOrderStats(String customerId) async {
    try {
      // This is a simplified count. For precise stats, you might use .count() queries
      // or a dedicated RPC function.
      final response = await Supabase.instance.client
          .from('orders')
          .select('fulfillment_status')
          .eq('customer_id', customerId);

      final List<dynamic> orders = response;

      final stats = {
        'total': orders.length,
        'pending': orders
            .where((o) => o['fulfillment_status'] == 'pending_owner')
            .length,
        'confirmed': orders
            .where((o) => o['fulfillment_status'] == 'confirmed_unpaid')
            .length,
        'in_transit': orders
            .where(
              (o) =>
                  o['fulfillment_status'] == 'picked_up' ||
                  o['fulfillment_status'] == 'in_transit' ||
                  o['fulfillment_status'] == 'arrived_destination' ||
                  o['fulfillment_status'] == 'offloading',
            )
            .length,
        'delivered': orders
            .where((o) => o['fulfillment_status'] == 'delivered')
            .length,
        'cancelled': orders
            .where((o) => o['fulfillment_status'] == 'cancelled')
            .length,
      };

      return stats;
    } catch (e) {
      print('❌ Error getting order stats: $e');
      return {};
    }
  }
}
