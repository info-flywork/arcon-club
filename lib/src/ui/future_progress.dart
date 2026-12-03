import 'package:flutter/material.dart';

/// Bir iş sürerken ekranın ortasında platforma uygun (iOS'ta Cupertino, Android'de Material)
/// dönen yükleme göstergesi. Dokunma engellenir, geri tuşuyla kapanmaz; iş bitince (hata olsa da) kalkar.
///
/// ```dart
/// await locale.setLocale(const Locale('en')).withProgress(context);
/// ```
extension FutureProgress<T> on Future<T> {
  Future<T> withProgress(BuildContext context) async {
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
    );
    nav.push(route);
    try {
      return await this;
    } finally {
      // İş sırasında ekranlar kapatılmış olabilir (ör. dil değişimi): yalnızca kendi göstergemizi kaldır
      if (route.isActive) nav.removeRoute(route);
    }
  }
}
