import 'package:flutter/widgets.dart';

/// ARCONNECT / dış uygulamalardan gelen `arconclub://…` bağlantıları.
///
/// Desteklenen biçimler:
/// - `arconclub://open/people`
/// - `arconclub://module/people`
/// - `arconclub://people`
/// - `arconclub://open?module=people`
class ClubDeepLink {
  ClubDeepLink._();

  /// Microsoft auth dönüşü (`arconclub://auth?code=…`) işlenmez.
  static String? moduleKeyFromUri(Uri uri) {
    if (uri.scheme != 'arconclub') return null;
    final host = uri.host.toLowerCase();
    if (host == 'auth') return null;

    String? key;
    if (host == 'open' || host == 'module') {
      key = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
    } else if (host.isNotEmpty) {
      key = host;
    }
    key ??= uri.queryParameters['module'] ?? uri.queryParameters['m'] ?? uri.queryParameters['key'];
    key = key?.trim().toLowerCase();
    if (key == null || key.isEmpty || key == 'club' || key == 'home' || key == 'open') return null;

    // Connect ürün anahtarları → Club modül anahtarları
    return switch (key) {
      'ai' || 'arcon_ai' || 'arcon-ai' => 'ai_hub',
      'academy' || 'ai-akademi' => 'akademi',
      'score' || 'arcon-skor' => 'skor',
      'to-do' || 'todos' || 'arcon-todo' => 'todo',
      'arcon-people' => 'people',
      'arcon-mag' => 'mag',
      'arcon-idea' => 'idea',
      'arcon-feedback' => 'feedback',
      'arcon-search' || 'arcon-search-demo' => 'search',
      _ => key,
    };
  }
}

/// Bekleyen derin bağlantı (giriş sonrası açılır).
class ClubPendingDeepLink extends ChangeNotifier {
  String? _moduleKey;

  String? get moduleKey => _moduleKey;

  void setModule(String? key) {
    final k = key?.trim();
    if (k == null || k.isEmpty) {
      if (_moduleKey != null) {
        _moduleKey = null;
        notifyListeners();
      }
      return;
    }
    if (_moduleKey == k) return;
    _moduleKey = k;
    notifyListeners();
  }

  String? take() {
    final k = _moduleKey;
    _moduleKey = null;
    if (k != null) notifyListeners();
    return k;
  }
}
