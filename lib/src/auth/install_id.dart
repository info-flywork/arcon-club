import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Bu kurulumun kalıcı kimliği: ilk girişte bir kez üretilir, güvenli depoda saklanır.
/// Girişte sunucuya gönderilir; sunucu aynı kurulumun önceki oturumunu kapatır,
/// böylece "Bağlı cihazlar"da aynı telefon tekrar tekrar görünmez.
/// (iOS'ta Keychain uygulama silinip kurulsa da korunur; Android'de silinince yenilenir.)
class InstallId {
  InstallId._();

  static const _key = 'arcon_install_id';
  static String? _cached;

  /// Testlerde değiştirilebilir.
  static FlutterSecureStorage storage = const FlutterSecureStorage();

  static Future<String> get() async {
    final cached = _cached;
    if (cached != null) return cached;
    try {
      var id = await storage.read(key: _key);
      if (id == null || !RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(id)) {
        id = _generate();
        await storage.write(key: _key, value: id);
      }
      return _cached = id;
    } catch (_) {
      return ''; // depo yoksa (test, eski cihaz) eski davranış: sunucu bir şey kapatmaz
    }
  }

  /// Giriş isteğine eklenecek alan; kimlik yoksa boş (alan hiç gönderilmez).
  static Future<Map<String, String>> field() async {
    final id = await get();
    return id.isEmpty ? const {} : {'install_id': id};
  }

  static String _generate() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  /// Testler için.
  static void resetForTest() => _cached = null;
}
