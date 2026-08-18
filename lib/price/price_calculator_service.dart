import 'dart:math';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../in/service/map_service.dart';
import 'price_breakdown.dart';

/// Price calculation using three legs: d1 (truck→pickup), d2 (pickup→delivery), d3 (delivery→truck).
///
/// Example (transit): BASE=1,150,000, fuelRate=2,800, d1=50, d2=200, d3=40, weightKg=900
///   f1=0.6, f2=0.4, f3=0.4 (no bonus; if weight > 30t then +0.1 each)
///   part1=84,000, part2=224,000, part3=44,800
///   totalPrice = 1,502,800
///
/// Example (local): isLocal=true => d1=0, d3=0, d2=200
///   part1=0, part2=224,000, part3=0
///   totalPrice = 1,374,000
class PriceCalculatorService {
  /// Fetch active pricing configuration from Supabase.
  /// Uses status=true, latest by created_at. Throws on failure.
  Future<Map<String, double>> _fetchPricingConfig() async {
    try {
      final response = await Supabase.instance.client
          .from('price_calculations')
          .select('base_price, fuel_rate')
          .eq('status', true)
          .order('created_at', ascending: false)
          .limit(1)
          .single();

      return {
        'base_price': (response['base_price'] as num).toDouble(),
        'fuel_rate': (response['fuel_rate'] as num).toDouble(),
      };
    } catch (e) {
      print('Error fetching pricing config: $e');
      rethrow;
    }
  }

  /// Get driving distance from MapService.getRoute. Returns 0 on failure.
  Future<double> _getDrivingDistanceKm(LatLng start, LatLng end) async {
    try {
      final r = await MapService.getRoute(start, end);
      return (r['distance_km'] as num).toDouble();
    } catch (e) {
      print('Error calculating route distance: $e');
      return 0.0;
    }
  }

  /// Calculate final trip price using the new formula.
  /// Uses three legs: d1 (truck→pickup), d2 (pickup→delivery), d3 (delivery→truck).
  /// If isLocal (truck at pickup), d1=0 and d3=0.
  Future<Map<String, dynamic>> calculatePriceWithBreakdown({
    required LatLng truckLocation,
    required LatLng pickupLocation,
    required LatLng deliveryLocation,
    bool emptyReturn = true,
    double roughRoadKm = 0,
    int loadingDays = 0,
    int travelDays = 0,
    double weightKg = 0,
  }) async {
    // 1. Fetch constants from Supabase
    final config = await _fetchPricingConfig();
    final double basePrice = config['base_price']!;
    final double fuelRate = config['fuel_rate']!;

    // 2. Determine isLocal: truck at pickup
    final bool isLocal = truckLocation.latitude == pickupLocation.latitude &&
        truckLocation.longitude == pickupLocation.longitude;

    // 3. Compute driving distances (all from MapService.getRoute)
    double d1 = 0;
    double d2 = 0;
    double d3 = 0;

    if (isLocal) {
      d1 = 0;
      d2 = await _getDrivingDistanceKm(pickupLocation, deliveryLocation);
      d3 = 0;
    } else {
      d1 = await _getDrivingDistanceKm(truckLocation, pickupLocation);
      d2 = await _getDrivingDistanceKm(pickupLocation, deliveryLocation);
      d3 = await _getDrivingDistanceKm(deliveryLocation, truckLocation);
    }

    // 4. Factors: base values, +0.1 each if weight > 30 tonnes
    double f1 = 0.6;
    double f2 = 0.4;
    double f3 = 0.4;
    if (weightKg > 30000) {
      f1 += 0.1;
      f2 += 0.1;
      f3 += 0.1;
    }

    // 5. Compute parts and total
    final double part1 = f1 * d1 * fuelRate;
    final double part2 = f2 * d2 * fuelRate;
    final double part3 = f3 * d3 * fuelRate;
    double totalPrice = basePrice + part1 + part2 + part3;
    totalPrice = max(totalPrice, 0);

    final breakdown = PriceBreakdown(
      basePrice: basePrice,
      fuelRate: fuelRate,
      isLocal: isLocal,
      weightKg: weightKg,
      factors: {'f1': f1, 'f2': f2, 'f3': f3},
      distancesKm: {'d1': d1, 'd2': d2, 'd3': d3},
      parts: {'part1': part1, 'part2': part2, 'part3': part3},
      totalPrice: totalPrice,
    );

    return {
      'final_price': totalPrice,
      'breakdown': breakdown.toMap(),
      'settings': {'base_price': basePrice, 'fuel_rate': fuelRate},
    };
  }
}
