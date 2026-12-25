import 'package:latlong2/latlong.dart';

/// El Menia landmarks for pickup/dropoff chips (model set 4 pattern).
/// Coordinates are dev approximations around the city centre - one file,
/// easy to correct from ground truth.
class Landmark {
  final String name;
  final LatLng point;

  /// Gazetteer category (مسجد، مدرسة، صحة...) — '' when unknown.
  /// Carried since the city directory (2026-11-26) groups by it.
  final String category;
  const Landmark(this.name, this.point, [this.category = '']);
}

const kElMeniaCenter = LatLng(30.5755, 2.8833);

const kLandmarks = <Landmark>[
  Landmark('وسط المدينة', LatLng(30.5755, 2.8833), 'حي'),
  Landmark('السوق الكبير', LatLng(30.58264, 2.88219), 'سوق'),
  Landmark('محطة المسافرين', LatLng(30.58517, 2.87865), 'نقل'),
  Landmark('المستشفى', LatLng(30.60032, 2.88499), 'صحة'),
];
