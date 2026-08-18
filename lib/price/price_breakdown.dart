/// Breakdown model for price calculation result.
class PriceBreakdown {
  final double basePrice;
  final double fuelRate;
  final bool isLocal;
  final double weightKg;
  final Map<String, double> factors;
  final Map<String, double> distancesKm;
  final Map<String, double> parts;
  final double totalPrice;

  const PriceBreakdown({
    required this.basePrice,
    required this.fuelRate,
    required this.isLocal,
    required this.weightKg,
    required this.factors,
    required this.distancesKm,
    required this.parts,
    required this.totalPrice,
  });

  Map<String, dynamic> toMap() {
    return {
      'basePrice': basePrice,
      'fuelRate': fuelRate,
      'isLocal': isLocal,
      'weightKg': weightKg,
      'factors': factors,
      'distancesKm': distancesKm,
      'parts': parts,
      'totalPrice': totalPrice,
    };
  }
}
