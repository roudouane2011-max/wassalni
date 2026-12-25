import 'api_client.dart';

/// Server feature flags read by the map layer (Stage B,
/// 2026-12-19). `map_orbit` is the owner's kill switch for the
/// whole map pack (free orbit, pause-on-pan + recenter, passenger
/// virtual camera, wider speed zoom, multi-angle VIP car):
/// OFF - the server default - every map path runs exactly the
/// pre-553 behaviour; ON, the orbit layer rides on top of the
/// untouched camera engine. The flag is re-read every minute by
/// both home surfaces so flipping it in the admin settings takes
/// effect on a running app within a minute, no new build.
bool mapOrbitEnabled = false;

/// Re-read the flag from GET /me/config. A failed read keeps the
/// last known value (starting OFF): a network hiccup must never
/// switch the map behaviour by itself. Returns true when the
/// value changed, so callers can rebuild / reset orbit state.
Future<bool> refreshMapOrbitFlag() async {
  try {
    final j = await api.request('GET', '/me/config');
    final f = (j['features'] as Map?)?.cast<String, dynamic>();
    final next = f?['map_orbit'] == true;
    if (next == mapOrbitEnabled) return false;
    mapOrbitEnabled = next;
    return true;
  } catch (_) {
    return false;
  }
}
