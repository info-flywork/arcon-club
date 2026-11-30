import 'package:shared_preferences/shared_preferences.dart';

/// Profildeki "Bildirimler" anahtarı: kapalıysa bu cihaz bildirim almaz (FCM belirteci silinir).
/// Varsayılan açık; telefonun kendi izni ayrıca sorulur (ilk açışta).
abstract final class PushPrefs {
  static const _key = 'arcon_push_on';

  static Future<bool> enabled() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_key) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> set(bool on) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, on);
    } catch (_) {}
  }
}
