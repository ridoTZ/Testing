import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../theme.dart';

// For type-safety, we define an enum for all truck types
enum TruckType {
  flatbed_container,
  Half_bed_Truck,
  flatbed,
  Container_or_Box_Board,
  Tanker_Trucks,
}

class SelectTruckTypePage extends StatefulWidget {
  const SelectTruckTypePage({super.key});

  @override
  State<SelectTruckTypePage> createState() => _SelectTruckTypePageState();
}

class _SelectTruckTypePageState extends State<SelectTruckTypePage> {
  // This variable will hold the currently selected truck type.
  // It's nullable because nothing is selected initially.
  TruckType? _selectedTruck;
  bool _didInitFromArgs = false;
  bool _didAutoContinue = false;

  TruckType? _parseTruckType(dynamic value) {
    if (value == null) return null;
    var normalized = value.toString().trim();
    if (normalized.isEmpty) return null;

    if (normalized.contains('.')) {
      normalized = normalized.split('.').last;
    }

    switch (normalized.toLowerCase()) {
      case 'flatbed_container':
        return TruckType.flatbed_container;
      case 'half_bed_truck':
        return TruckType.Half_bed_Truck;
      case 'flatbed':
        return TruckType.flatbed;
      case 'container_or_box_board':
        return TruckType.Container_or_Box_Board;
      case 'tanker_trucks':
        return TruckType.Tanker_Trucks;
      default:
        return null;
    }
  }

  void _continueWithSelectedTruck(Map<String, dynamic>? arguments) {
    if (_selectedTruck == null) return;

    final double distance = arguments?['distance'] as double? ?? 0.0;
    Navigator.pushNamed(
      context,
      "/select_truck",
      arguments: {
        'pickup': arguments?['pickup'],
        'destination': arguments?['destination'],
        'pickup_note': arguments?['pickup_note'],
        'destination_note': arguments?['destination_note'],
        'distance': distance,
        'truck_type': _selectedTruck,
        'pickup_latitude': arguments?['pickup_latitude'],
        'pickup_longitude': arguments?['pickup_longitude'],
        'destination_latitude': arguments?['destination_latitude'],
        'destination_longitude': arguments?['destination_longitude'],
      },
    );
  }

  void _initializeFromArguments(Map<String, dynamic>? arguments) {
    if (_didInitFromArgs) return;
    _didInitFromArgs = true;

    final parsed = _parseTruckType(arguments?['truck_type']);
    if (parsed != null) {
      _selectedTruck = parsed;
    }

    final shouldAutoContinue =
        arguments?['auto_continue_to_truck_selection'] == true;
    if (shouldAutoContinue && parsed != null && !_didAutoContinue) {
      _didAutoContinue = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _continueWithSelectedTruck(arguments);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Receive parameters from Step 1
    final arguments =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _initializeFromArguments(arguments);

    // Extract distance from arguments, default to 0.0 if not provided
    final double distance = arguments?['distance'] as double? ?? 0.0;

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
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'truck_type.title'.tr(),
          style: const TextStyle(
            color: AppTheme.primaryTextColor,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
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
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Use Expanded to make the list of options take up available space
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Display Distance
                    if (distance > 0.0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Text(
                          'Estimated Distance: ${distance.toStringAsFixed(1)} km',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                      ),
                    _buildTruckOption(
                      title: 'truck_type.flatbed_container'.tr(),
                      description: 'truck_type.flatbed_container_desc'.tr(),
                      imagePath: 'assets/images/flatbed_container_truck.png',
                      type: TruckType.flatbed_container,
                    ),
                    const SizedBox(height: 16),
                    _buildTruckOption(
                      title: 'truck_type.half_bed'.tr(),
                      description: 'truck_type.half_bed_desc'.tr(),
                      imagePath: 'assets/images/half_bed_truck.png',
                      type: TruckType.Half_bed_Truck,
                    ),
                    const SizedBox(height: 16),
                    _buildTruckOption(
                      title: 'truck_type.flatbed'.tr(),
                      description: 'truck_type.flatbed_desc'.tr(),
                      imagePath: 'assets/images/flatbed_truck.png',
                      type: TruckType.flatbed,
                    ),
                    const SizedBox(height: 16),
                    _buildTruckOption(
                      title: 'truck_type.container_box'.tr(),
                      description: 'truck_type.container_box_desc'.tr(),
                      imagePath: 'assets/images/container_box_truck.png',
                      type: TruckType.Container_or_Box_Board,
                    ),
                    const SizedBox(height: 16),
                    _buildTruckOption(
                      title: 'truck_type.tanker'.tr(),
                      description: 'truck_type.tanker_desc'.tr(),
                      imagePath: 'assets/images/tanker_truck.png',
                      type: TruckType.Tanker_Trucks,
                    ),
                  ],
                ),
              ),
            ),

            // The Continue button at the bottom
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
                  // The button is disabled if `_selectedTruck` is null
                  onPressed: _selectedTruck == null
                      ? null
                      : () => _continueWithSelectedTruck(arguments),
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
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'common.continue'.tr(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A helper widget to build a selectable truck option to avoid code repetition.
  Widget _buildTruckOption({
    required String title,
    required String description,
    required String imagePath,
    required TruckType type,
  }) {
    final bool isSelected = _selectedTruck == type;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedTruck = type;
        });
      },
      child: Container(
        padding: const EdgeInsets.all(14.0),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppTheme.primaryBlue : AppTheme.cardColor,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            // Image container with fixed size
            Container(
              width: 90,
              height: 90,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.cardColor.withOpacity(0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(imagePath, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(width: 14),
            // Text content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.secondaryTextColor.withOpacity(0.7),
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Radio button on the right
            Radio<TruckType>(
              value: type,
              groupValue: _selectedTruck,
              onChanged: (TruckType? value) {
                setState(() {
                  _selectedTruck = value;
                });
              },
              activeColor: AppTheme.primaryBlue,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}
