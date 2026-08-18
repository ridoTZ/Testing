import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:geolocator/geolocator.dart';

// Assuming AppTheme is defined in this path
import '../../theme.dart';

class Truck {
  final String id;
  final String ownerId;
  final String? imageUrl;
  final String truckType;
  final String registration;
  final String state;
  final int capacityKg;
  final String? nickname;
  final double? latitude;
  final double? longitude;
  final String? driverName;

  // Added field for distance
  double? distanceFromPickup;

  Truck({
    required this.id,
    required this.ownerId,
    this.imageUrl,
    required this.truckType,
    required this.registration,
    required this.state,
    required this.capacityKg,
    this.nickname,
    this.latitude,
    this.longitude,
    this.driverName,
    this.distanceFromPickup,
  });

  factory Truck.fromJson(Map<String, dynamic> json) {
    return Truck(
      id: json['id'],
      ownerId:
          json['truck_firm_id'] ??
          json['owner_id'] ??
          '', // Handle potential schema difference
      imageUrl: json['image_url'],
      truckType: json['truck_type'],
      registration: json['registration'],
      state: (json['state'] ?? '').toString(),
      capacityKg: json['capacity_kg'],
      nickname: json['nickname'],
      latitude: json['latitude'] != null
          ? double.tryParse(json['latitude'].toString())
          : null,
      longitude: json['longitude'] != null
          ? double.tryParse(json['longitude'].toString())
          : null,
      driverName: json['driver_name'],
    );
  }

  bool get isAvailable => state.toLowerCase() == 'available';

  String get displayName => nickname ?? 'Truck $registration';

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'truck_firm_id': ownerId,
      'image_url': imageUrl,
      'truck_type': truckType,
      'registration': registration,
      'state': state,
      'capacity_kg': capacityKg,
      'nickname': nickname,
      'latitude': latitude,
      'longitude': longitude,
      'driver_name': driverName,
      'distance_from_pickup': distanceFromPickup,
    };
  }
}

class SelectTrucksPage extends StatefulWidget {
  const SelectTrucksPage({super.key});

  @override
  State<SelectTrucksPage> createState() => _SelectTrucksPageState();
}

class _SelectTrucksPageState extends State<SelectTrucksPage> {
  final TextEditingController _searchController = TextEditingController();

  // Multi-select filters
  final Set<String> _activeFilters =
      {}; // available, capacity_asc, capacity_desc, near_me

  String _searchQuery = '';
  List<Truck> _allTrucks = [];
  bool _isLoading = true;
  String? _errorMessage;

  // Filtered and sorted trucks based on search and filters
  List<Truck> get _filteredTrucks {
    List<Truck> results = List.from(_allTrucks);

    // Apply search filter
    if (_searchQuery.isNotEmpty) {
      results = results.where((truck) {
        final query = _searchQuery.toLowerCase();
        return truck.displayName.toLowerCase().contains(query) ||
            truck.registration.toLowerCase().contains(query) ||
            truck.truckType.toLowerCase().contains(query);
      }).toList();
    }

    // Apply availability filter
    if (_activeFilters.contains('available')) {
      results = results.where((truck) => truck.isAvailable).toList();
    }

    // Apply near me filter (sort by distance)
    if (_activeFilters.contains('near_me') ||
        results.any((t) => t.distanceFromPickup != null)) {
      results.sort((a, b) {
        if (a.distanceFromPickup == null && b.distanceFromPickup == null)
          return 0;
        if (a.distanceFromPickup == null) return 1;
        if (b.distanceFromPickup == null) return -1;
        return a.distanceFromPickup!.compareTo(b.distanceFromPickup!);
      });
    }

    // Apply capacity sorting
    if (_activeFilters.contains('capacity_asc')) {
      results.sort((a, b) => a.capacityKg.compareTo(b.capacityKg));
    } else if (_activeFilters.contains('capacity_desc')) {
      results.sort((a, b) => b.capacityKg.compareTo(b.capacityKg));
    }

    return results;
  }

  Truck? get _systemMatchedTruck {
    final available = _filteredTrucks
        .where((truck) => truck.isAvailable)
        .toList();
    if (available.isEmpty) return null;

    available.sort((a, b) {
      final aDistance = a.distanceFromPickup ?? double.infinity;
      final bDistance = b.distanceFromPickup ?? double.infinity;

      final distanceComparison = aDistance.compareTo(bDistance);
      if (distanceComparison != 0) return distanceComparison;

      // Cost-efficient heuristic: lower capacity tends to be cheaper.
      return a.capacityKg.compareTo(b.capacityKg);
    });

    return available.first;
  }

  List<Truck> get _manualSelectionTrucks {
    final matched = _systemMatchedTruck;
    if (matched == null) return _filteredTrucks;
    return _filteredTrucks.where((truck) => truck.id != matched.id).toList();
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Fetch trucks when the page is loaded
    final arguments =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    if (arguments != null && _allTrucks.isEmpty) {
      _fetchTrucks(arguments['truck_type']);
    }
  }

  Future<void> _fetchTrucks(dynamic truckTypeEnum) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Convert enum to string for DB query
      String truckTypeStr = truckTypeEnum.toString().split('.').last;
      String dbTruckType = _convertTruckTypeToDbFormat(truckTypeStr);

      final response = await Supabase.instance.client
          .from('trucks')
          .select()
          .eq('truck_type', dbTruckType);

      final List<dynamic> data = response as List<dynamic>;
      List<Truck> trucks = data.map((json) => Truck.fromJson(json)).toList();

      // Calculate distances
      final arguments =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final double? pickupLat = arguments?['pickup_latitude'];
      final double? pickupLng = arguments?['pickup_longitude'];

      if (pickupLat != null && pickupLng != null) {
        for (var truck in trucks) {
          if (truck.latitude != null && truck.longitude != null) {
            double distanceInMeters = Geolocator.distanceBetween(
              pickupLat,
              pickupLng,
              truck.latitude!,
              truck.longitude!,
            );
            truck.distanceFromPickup = distanceInMeters / 1000; // Convert to km
          }
        }

        // Initial sort by distance
        trucks.sort((a, b) {
          if (a.distanceFromPickup == null && b.distanceFromPickup == null)
            return 0;
          if (a.distanceFromPickup == null) return 1;
          if (b.distanceFromPickup == null) return -1;
          return a.distanceFromPickup!.compareTo(b.distanceFromPickup!);
        });
      }

      setState(() {
        _allTrucks = trucks;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to load trucks: ${e.toString()}';
        _isLoading = false;
      });
    }
  }

  String _convertTruckTypeToDbFormat(String truckType) {
    // Map from enum format to database format
    switch (truckType) {
      case 'flatbed_container':
        return 'flatbed_container';
      case 'Half_bed_Truck':
        return 'Half_bed_Truck';
      case 'flatbed':
        return 'Flatbed';
      case 'Container_or_Box_Board':
        return 'Container_or_Box_Board';
      case 'Tanker_Trucks':
        return 'Tanker_Trucks';
      default:
        return truckType;
    }
  }

  void _toggleFilter(String filter) {
    setState(() {
      // Handle mutually exclusive capacity filters
      if (filter == 'capacity_asc') {
        _activeFilters.remove('capacity_desc');
        if (_activeFilters.contains('capacity_asc')) {
          _activeFilters.remove('capacity_asc');
        } else {
          _activeFilters.add('capacity_asc');
        }
      } else if (filter == 'capacity_desc') {
        _activeFilters.remove('capacity_asc');
        if (_activeFilters.contains('capacity_desc')) {
          _activeFilters.remove('capacity_desc');
        } else {
          _activeFilters.add('capacity_desc');
        }
      } else {
        // Toggle other filters
        if (_activeFilters.contains(filter)) {
          _activeFilters.remove(filter);
        } else {
          _activeFilters.add(filter);
        }
      }
    });
  }

  void _clearAllFilters() {
    setState(() {
      _activeFilters.clear();
      _searchQuery = '';
      _searchController.clear();
    });
  }

  void _showFilterBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          decoration: const BoxDecoration(
            color: AppTheme.surfaceColor,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'select_trucks.filter_title'.tr(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryTextColor,
                      letterSpacing: -0.3,
                    ),
                  ),
                  if (_activeFilters.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _clearAllFilters();
                        });
                        setModalState(() {});
                      },
                      child: Text(
                        'select_trucks.clear_all'.tr(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              _buildFilterCheckbox(
                'available',
                'select_trucks.filter_available'.tr(),
                Icons.check_circle_outline,
                setModalState,
              ),
              _buildFilterCheckbox(
                'capacity_asc',
                'select_trucks.filter_capacity_asc'.tr(),
                Icons.arrow_upward,
                setModalState,
              ),
              _buildFilterCheckbox(
                'capacity_desc',
                'select_trucks.filter_capacity_desc'.tr(),
                Icons.arrow_downward,
                setModalState,
              ),
              _buildFilterCheckbox(
                'near_me',
                'select_trucks.filter_near_me'.tr(),
                Icons.location_on_outlined,
                setModalState,
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterCheckbox(
    String value,
    String label,
    IconData icon,
    StateSetter setModalState,
  ) {
    final isSelected = _activeFilters.contains(value);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      secondary: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primaryBlue.withOpacity(0.1)
              : AppTheme.cardColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 20,
          color: isSelected
              ? AppTheme.primaryBlue
              : AppTheme.secondaryTextColor.withOpacity(0.6),
        ),
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          color: AppTheme.primaryTextColor,
          letterSpacing: -0.2,
        ),
      ),
      value: isSelected,
      activeColor: AppTheme.primaryBlue,
      onChanged: (bool? newValue) {
        setState(() {
          _toggleFilter(value);
        });
        setModalState(() {});
      },
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Receive all parameters from previous pages
    final arguments =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    final filteredCount = _filteredTrucks.length;
    final totalCount = _allTrucks.length;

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
          'select_trucks.title'.tr(),
          style: const TextStyle(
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
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryBlue),
            )
          : _errorMessage != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 64,
                    color: AppTheme.errorColor.withOpacity(0.5),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.secondaryTextColor.withOpacity(0.7),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => _fetchTrucks(arguments?['truck_type']),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                // Search and Filter Section
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  color: AppTheme.surfaceColor,
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 46,
                          decoration: BoxDecoration(
                            color: AppTheme.cardColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: TextField(
                            controller: _searchController,
                            decoration: InputDecoration(
                              hintText: 'select_trucks.search_hint'.tr(),
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: AppTheme.secondaryTextColor.withOpacity(
                                  0.6,
                                ),
                                fontWeight: FontWeight.w400,
                              ),
                              prefixIcon: Icon(
                                Icons.search,
                                color: AppTheme.secondaryTextColor.withOpacity(
                                  0.6,
                                ),
                                size: 20,
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: Icon(
                                        Icons.clear,
                                        size: 20,
                                        color: AppTheme.secondaryTextColor
                                            .withOpacity(0.6),
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: Colors.transparent,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: AppTheme.primaryBlue.withOpacity(0.3),
                                  width: 1,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: _showFilterBottomSheet,
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: _activeFilters.isNotEmpty
                                ? AppTheme.primaryBlue
                                : AppTheme.cardColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Stack(
                            children: [
                              Center(
                                child: Icon(
                                  Icons.tune,
                                  color: _activeFilters.isNotEmpty
                                      ? Colors.white
                                      : AppTheme.secondaryTextColor.withOpacity(
                                          0.7,
                                        ),
                                  size: 20,
                                ),
                              ),
                              if (_activeFilters.isNotEmpty)
                                Positioned(
                                  right: 8,
                                  top: 8,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '${_activeFilters.length}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primaryBlue,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Active Filter Chips
                if (_activeFilters.isNotEmpty || _searchQuery.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                    color: AppTheme.surfaceColor,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (_searchQuery.isNotEmpty)
                            _buildFilterChip('Search: "$_searchQuery"', () {
                              _searchController.clear();
                            }),
                          ..._activeFilters.map((filter) {
                            return _buildFilterChip(
                              _getFilterLabel(filter),
                              () {
                                _toggleFilter(filter);
                              },
                            );
                          }),
                          if (_activeFilters.isNotEmpty ||
                              _searchQuery.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: GestureDetector(
                                onTap: _clearAllFilters,
                                child: Text(
                                  'select_trucks.clear_all'.tr(),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                // Results Count
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'select_trucks.results_count'.tr(
                          args: [
                            filteredCount.toString(),
                            totalCount.toString(),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.secondaryTextColor.withOpacity(0.8),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_systemMatchedTruck != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.primaryBlue.withOpacity(0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'System match',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryBlue,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_systemMatchedTruck!.displayName} • ${_systemMatchedTruck!.registration}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _systemMatchedTruck!.distanceFromPickup != null
                              ? 'Nearest and cost efficient by our system (${_systemMatchedTruck!.distanceFromPickup!.toStringAsFixed(1)} km)'
                              : 'Cost efficient by our system',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.secondaryTextColor.withOpacity(0.8),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () =>
                                _selectTruck(_systemMatchedTruck!, arguments),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primaryBlue,
                              side: BorderSide(
                                color: AppTheme.primaryBlue.withOpacity(0.5),
                              ),
                            ),
                            child: const Text('Use auto match'),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (_manualSelectionTrucks.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Other manual selection cars',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.secondaryTextColor,
                        ),
                      ),
                    ),
                  ),

                // Trucks List
                Expanded(
                  child: _manualSelectionTrucks.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.search_off,
                                size: 64,
                                color: AppTheme.secondaryTextColor.withOpacity(
                                  0.3,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _systemMatchedTruck == null
                                    ? 'select_trucks.no_results'.tr()
                                    : 'No other manual trucks available',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppTheme.secondaryTextColor
                                      .withOpacity(0.7),
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                          itemCount: _manualSelectionTrucks.length,
                          itemBuilder: (context, index) {
                            final truck = _manualSelectionTrucks[index];
                            return _TruckCard(
                              truck: truck,
                              previousArguments: arguments,
                              onSelect: () => _selectTruck(truck, arguments),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildFilterChip(String label, VoidCallback onRemove) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.primaryBlue,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onRemove,
            child: const Icon(
              Icons.close,
              size: 16,
              color: AppTheme.primaryBlue,
            ),
          ),
        ],
      ),
    );
  }

  String _getFilterLabel(String filter) {
    switch (filter) {
      case 'available':
        return 'select_trucks.filter_available'.tr();
      case 'capacity_asc':
        return 'select_trucks.filter_capacity_asc'.tr();
      case 'capacity_desc':
        return 'select_trucks.filter_capacity_desc'.tr();
      case 'near_me':
        return 'select_trucks.filter_near_me'.tr();
      default:
        return filter;
    }
  }

  void _selectTruck(Truck truck, Map<String, dynamic>? previousArguments) {
    Navigator.pushNamed(
      context,
      '/package_details_page',
      arguments: {
        'pickup': previousArguments?['pickup'],
        'destination': previousArguments?['destination'],
        'pickup_note': previousArguments?['pickup_note'],
        'destination_note': previousArguments?['destination_note'],
        'pickup_description': previousArguments?['pickup_note'],
        'destination_description': previousArguments?['destination_note'],
        'pickup_latitude': previousArguments?['pickup_latitude'],
        'pickup_longitude': previousArguments?['pickup_longitude'],
        'destination_latitude': previousArguments?['destination_latitude'],
        'destination_longitude': previousArguments?['destination_longitude'],
        'truck_type': previousArguments?['truck_type'],
        'distance': previousArguments?['distance'] ?? 0.0,
        'truck': truck.toJson(),
      },
    );
  }
}

/// A self-contained widget to display a single truck card.
class _TruckCard extends StatelessWidget {
  final Truck truck;
  final Map<String, dynamic>? previousArguments;
  final VoidCallback? onSelect;

  const _TruckCard({
    required this.truck,
    this.previousArguments,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.cardColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Truck Details
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Truck Name and Registration
                Row(
                  children: [
                    // Truck Icon
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.local_shipping_outlined,
                        color: AppTheme.primaryBlue,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            truck.displayName,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryTextColor,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryBlue.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  truck.registration,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.primaryBlue,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Availability Badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: truck.isAvailable
                            ? AppTheme.successColor.withOpacity(0.1)
                            : AppTheme.errorColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: truck.isAvailable
                                  ? AppTheme.successColor
                                  : AppTheme.errorColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            truck.isAvailable
                                ? 'select_trucks.available'.tr()
                                : 'select_trucks.unavailable'.tr(),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: truck.isAvailable
                                  ? AppTheme.successColor
                                  : AppTheme.errorColor,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Truck Specs
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.cardColor.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildSpecItem(
                          icon: Icons.category_outlined,
                          label: 'select_trucks.type'.tr(),
                          value: truck.truckType,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 40,
                        color: AppTheme.secondaryTextColor.withOpacity(0.1),
                      ),
                      Expanded(
                        child: _buildSpecItem(
                          icon: Icons.fitness_center_outlined,
                          label: 'select_trucks.capacity'.tr(),
                          value: '${truck.capacityKg} Kg',
                        ),
                      ),
                    ],
                  ),
                ),

                // Show Distance
                if (truck.distanceFromPickup != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.location_on,
                          size: 16,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${truck.distanceFromPickup!.toStringAsFixed(1)} km from pickup',
                          style: const TextStyle(
                            fontSize: 14,
                            color: Colors.grey,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 16),

                // Action Button
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: truck.isAvailable ? onSelect : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppTheme.secondaryTextColor
                          .withOpacity(0.15),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'select_trucks.select_button'.tr(),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Helper to build a spec item with icon
  Widget _buildSpecItem({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Column(
      children: [
        Icon(icon, size: 20, color: AppTheme.primaryBlue.withOpacity(0.7)),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: AppTheme.secondaryTextColor.withOpacity(0.7),
            fontWeight: FontWeight.w400,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryTextColor,
            letterSpacing: -0.2,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
