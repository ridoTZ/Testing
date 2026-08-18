import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Assuming AppTheme and PriceCalculatorService are defined in these paths
import '../../price/price_calculator_service.dart';
import '../../theme.dart';

class OrderDetailsPage extends StatefulWidget {
  const OrderDetailsPage({super.key});

  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  late PriceCalculatorService _priceCalculator;

  String _selectedPackageType = 'Documents';
  final _weightController = TextEditingController();
  final _otherPackageController = TextEditingController();

  final List<String> _packageTypes = [
    'Documents',
    'Electronics',
    'Furniture',
    'Food Items',
    'Clothing',
    'Fragile Items',
    'Other',
  ];

  // Price calculation state
  bool _isCalculatingPrice = false;
  double _calculatedPrice = 0.0;
  Map<String, dynamic>? _priceBreakdown;

  bool get _showOtherField => _selectedPackageType == 'Other';

  bool get _canProceed {
    // Ensure package type is selected
    if (_selectedPackageType.isEmpty) return false;
    // Ensure weight is filled and valid
    if (_weightController.text.isEmpty ||
        double.tryParse(_weightController.text) == null)
      return false;
    // Ensure other package field is filled if "Other" is selected
    if (_showOtherField && _otherPackageController.text.trim().isEmpty)
      return false;
    // Ensure price is calculated and valid
    return _calculatedPrice > 0 && !_isCalculatingPrice;
  }

  @override
  void initState() {
    super.initState();
    _priceCalculator = PriceCalculatorService(); // Initialize service

    // Calculate price immediately on init
    _calculatePrice();

    // Listen to changes to update UI state (button enable/disable)
    _weightController.addListener(() {
      setState(() {});
      _calculatePrice(); // Recalculate when weight changes (> 30t adds +0.1 to factors)
    });
    _otherPackageController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _weightController.dispose();
    _otherPackageController.dispose();
    super.dispose();
  }

  Future<void> _calculatePrice() async {
    print("🚀 STARTING PRICE CALCULATION 🚀");

    // Get arguments
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    print("📦 Args received: $args");

    // Check if we have necessary location data
    if (args == null) {
      print("❌ Args are NULL");
      return;
    }

    if (args['pickup_latitude'] == null) print("❌ missing pickup_latitude");
    if (args['destination_latitude'] == null)
      print("❌ missing destination_latitude");
    if (args['truck'] == null) print("❌ missing truck data");

    if (args['pickup_latitude'] == null ||
        args['destination_latitude'] == null ||
        args['truck'] == null) {
      print("❌ Missing required arguments for calculation");
      return;
    }

    setState(() {
      _isCalculatingPrice = true;
    });

    try {
      // Extract locations
      final truckData = args['truck'] as Map<String, dynamic>;
      final truckLat = truckData['latitude'] != null
          ? double.parse(truckData['latitude'].toString())
          : 0.0;
      final truckLng = truckData['longitude'] != null
          ? double.parse(truckData['longitude'].toString())
          : 0.0;

      final pickupLat = args['pickup_latitude'] as double;
      final pickupLng = args['pickup_longitude'] as double;

      final destLat = args['destination_latitude'] as double;
      final destLng = args['destination_longitude'] as double;

      print("📍 Truck Location: $truckLat, $truckLng");
      print("📍 Pickup Location: $pickupLat, $pickupLng");
      print("📍 Destination Location: $destLat, $destLng");

      // Weight in tonnes from UI -> convert to kg for formula (30 tonnes = 30,000 kg)
      final weightTons = double.tryParse(_weightController.text) ?? 0.0;
      final weightKg = weightTons * 1000;

      final result = await _priceCalculator.calculatePriceWithBreakdown(
        truckLocation: LatLng(truckLat, truckLng),
        pickupLocation: LatLng(pickupLat, pickupLng),
        deliveryLocation: LatLng(destLat, destLng),
        emptyReturn: true,
        roughRoadKm: 0,
        loadingDays: 1,
        travelDays: 0,
        weightKg: weightKg,
      );

      print("✅ Price Calculated Result: $result");

      setState(() {
        _calculatedPrice = (result['final_price'] as num).toDouble();
        _priceBreakdown = result;
        _isCalculatingPrice = false;
      });
    } catch (e, stack) {
      print('❌ Error calculating price: $e');
      print(stack);
      setState(() {
        _calculatedPrice = 0.0;
        _priceBreakdown = null;
        _isCalculatingPrice = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to calculate price: ${e.toString()}'),
            backgroundColor: AppTheme.errorColor,
          ),
        );
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Arguments are available here. Call calculation if not done yet.
    if (_calculatedPrice == 0.0 && !_isCalculatingPrice) {
      _calculatePrice();
    }
  }

  void _showConfirmationDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_outline,
                size: 48,
                color: AppTheme.primaryBlue,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'order.confirmation_title'.tr(),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryTextColor,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'order.confirmation_message'.tr(),
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.secondaryTextColor.withOpacity(0.8),
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      side: BorderSide(color: AppTheme.cardColor, width: 1),
                    ),
                    child: Text(
                      'order.review'.tr(),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryTextColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      _confirmOrder();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      'order.confirm'.tr(),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _confirmOrder() {
    if (Supabase.instance.client.auth.currentUser == null) {
      Navigator.pushNamed(context, '/login');
      return;
    }

    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    final orderData = {
      // From Step 1
      'pickup': args?['pickup'] ?? '',
      'pickup_description': args?['pickup_description'] ?? '',
      'pickup_latitude': args?['pickup_latitude'],
      'pickup_longitude': args?['pickup_longitude'],
      'destination': args?['destination'] ?? '',
      'destination_description': args?['destination_description'] ?? '',
      'destination_latitude': args?['destination_latitude'],
      'destination_longitude': args?['destination_longitude'],
      'distance': args?['distance'] ?? 0.0,

      // From Step 2
      'truck_type': args?['truck_type'],

      // From Step 3 - Full truck data
      'truck': args?['truck'],

      // From Step 4
      'package_type': _showOtherField
          ? _otherPackageController.text
          : _selectedPackageType,
      'weight_tons': double.tryParse(_weightController.text) ?? 0.0,
      'total_charges': _calculatedPrice,
      'price_breakdown': _priceBreakdown,
    };

    Navigator.pushReplacementNamed(
      context,
      '/order_success',
      arguments: orderData,
    );
  }

  @override
  Widget build(BuildContext context) {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final distanceKm = args?['distance'] as double? ?? 0.0;

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppTheme.surfaceColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back,
            color: AppTheme.primaryTextColor,
            size: 22,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'order.details_title'.tr(),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryTextColor,
            letterSpacing: -0.3,
          ),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.popUntil(context, (route) => route.isFirst),
            child: Text(
              'order.cancel'.tr(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppTheme.secondaryTextColor.withOpacity(0.8),
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Journey Summary Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.cardColor, width: 1),
                    ),
                    child: Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: AppTheme.successColor.withOpacity(
                                      0.1,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.my_location,
                                    color: AppTheme.successColor,
                                    size: 16,
                                  ),
                                ),
                                CustomPaint(
                                  size: const Size(1, 40),
                                  painter: DashedLinePainter(),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: AppTheme.errorColor.withOpacity(0.1),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.location_on_rounded,
                                    color: AppTheme.errorColor,
                                    size: 16,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    args?['pickup'] ?? 'N/A',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.primaryTextColor,
                                    ),
                                  ),
                                  const SizedBox(height: 26),
                                  Text(
                                    args?['destination'] ?? 'N/A',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.primaryTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (distanceKm > 0) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.straighten,
                                  size: 16,
                                  color: AppTheme.primaryBlue,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Distance: ${distanceKm.toStringAsFixed(1)} km',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Package Details Section
                  Text(
                    'order.package_details'.tr(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Package Type Dropdown
                  Text(
                    'order.package_type'.tr(),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.secondaryTextColor.withOpacity(0.8),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.cardColor, width: 1),
                    ),
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedPackageType,
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            _selectedPackageType = value;
                            if (!_showOtherField) {
                              _otherPackageController.clear();
                            }
                            // _calculatePrice(); // Removed as price doesn't depend on package type anymore
                          });
                        }
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.transparent,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: AppTheme.primaryTextColor,
                      ),
                      items: _packageTypes.map((type) {
                        return DropdownMenuItem(value: type, child: Text(type));
                      }).toList(),
                    ),
                  ),

                  // Other Package Type Field (Conditional)
                  if (_showOtherField) ...[
                    const SizedBox(height: 12),
                    Text(
                      'order.specify_package'.tr(),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.secondaryTextColor.withOpacity(0.8),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.cardColor, width: 1),
                      ),
                      child: TextField(
                        controller: _otherPackageController,
                        onChanged: (value) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'order.specify_package_hint'.tr(),
                          hintStyle: TextStyle(
                            fontSize: 14,
                            color: AppTheme.secondaryTextColor.withOpacity(0.6),
                            fontWeight: FontWeight.w400,
                          ),
                          filled: true,
                          fillColor: Colors.transparent,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),

                  // Weight Field
                  Text(
                    'order.weight_tons'.tr(),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.secondaryTextColor.withOpacity(0.8),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.cardColor, width: 1),
                    ),
                    child: TextField(
                      controller: _weightController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (value) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'order.weight_hint'.tr(),
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color: AppTheme.secondaryTextColor.withOpacity(0.6),
                          fontWeight: FontWeight.w400,
                        ),
                        suffixText: 'Tons',
                        suffixStyle: TextStyle(
                          fontSize: 14,
                          color: AppTheme.secondaryTextColor.withOpacity(0.8),
                          fontWeight: FontWeight.w500,
                        ),
                        filled: true,
                        fillColor: Colors.transparent,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Cost Breakdown
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.cardColor.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _isCalculatingPrice
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16.0),
                              child: CircularProgressIndicator(
                                color: AppTheme.primaryBlue,
                                strokeWidth: 2,
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              if (_priceBreakdown != null) ...[
                                ..._buildBreakdownRows(_priceBreakdown!),
                                const Divider(height: 24),
                              ],
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'order.total'.tr(),
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.primaryTextColor,
                                    ),
                                  ),
                                  Text(
                                    _calculatedPrice > 0
                                        ? 'Tsh ${NumberFormat('#,###').format(_calculatedPrice)}'
                                        : 'Tsh 0',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.primaryBlue,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Button
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: BoxDecoration(
              color: AppTheme.surfaceColor,
              boxShadow: [
                BoxShadow(
                  color: AppTheme.shadowColor.withOpacity(0.05),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _canProceed ? _showConfirmationDialog : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppTheme.secondaryTextColor
                      .withOpacity(0.15),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'order.confirm_order'.tr(),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBreakdownRows(Map<String, dynamic> priceBreakdown) {
    final breakdown = priceBreakdown['breakdown'] as Map<String, dynamic>?;
    if (breakdown == null) return [];

    final distancesKm = breakdown['distancesKm'] as Map<String, dynamic>? ?? {};
    final parts = breakdown['parts'] as Map<String, dynamic>? ?? {};
    final basePrice = (breakdown['basePrice'] as num?)?.toDouble() ?? 0.0;

    final d1 = (distancesKm['d1'] as num?)?.toDouble() ?? 0.0;
    final d2 = (distancesKm['d2'] as num?)?.toDouble() ?? 0.0;
    final d3 = (distancesKm['d3'] as num?)?.toDouble() ?? 0.0;
    final part1 = (parts['part1'] as num?)?.toDouble() ?? 0.0;
    final part2 = (parts['part2'] as num?)?.toDouble() ?? 0.0;
    final part3 = (parts['part3'] as num?)?.toDouble() ?? 0.0;

    final rows = <Widget>[];
    if (d1 > 0 || part1 > 0) {
      rows.add(_buildCostRow(
        'Truck → Pickup (${d1.toStringAsFixed(1)} km)',
        part1,
      ));
      rows.add(const SizedBox(height: 8));
    }
    if (d2 > 0 || part2 > 0) {
      rows.add(_buildCostRow(
        'Pickup → Delivery (${d2.toStringAsFixed(1)} km)',
        part2,
      ));
      rows.add(const SizedBox(height: 8));
    }
    if (d3 > 0 || part3 > 0) {
      rows.add(_buildCostRow(
        'Delivery → Truck (${d3.toStringAsFixed(1)} km)',
        part3,
      ));
      rows.add(const SizedBox(height: 8));
    }
    rows.add(_buildCostRow('Base Charge', basePrice));

    return rows;
  }

  Widget _buildCostRow(
    String label,
    double amount, {
    bool isCurrency = true,
    String suffix = '',
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: AppTheme.secondaryTextColor.withOpacity(0.8),
          ),
        ),
        Text(
          isCurrency
              ? 'Tsh ${NumberFormat('#,###').format(amount)}'
              : '${amount.toStringAsFixed(1)}$suffix',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryTextColor,
          ),
        ),
      ],
    );
  }
}

/// A custom painter to draw a vertical dashed line.
class DashedLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    double dashHeight = 4, dashSpace = 3, startY = 0;
    final paint = Paint()
      ..color = AppTheme.secondaryTextColor.withOpacity(0.3)
      ..strokeWidth = 1.5;
    while (startY < size.height) {
      canvas.drawLine(Offset(0, startY), Offset(0, startY + dashHeight), paint);
      startY += dashHeight + dashSpace;
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
