import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/i18n.dart';

/// Uygulama dili (TR / EN). Hesap diliyle eşittir: seçim sunucuya (webdeki hesap diline) yazılır,
/// girişte hesaptaki dil uygulanır. Bu telefonda da saklanır ki açılışta hemen doğru dil gelsin.
class ArconLocaleController extends ValueNotifier<Locale> {
  ArconLocaleController() : super(Locale(AppLang.code));

  static const _key = 'arcon-locale';

  static const supported = <Locale>[Locale('tr'), Locale('en')];

  /// Hesaba yazma (oturum açıksa); [ArconApp] bağlar.
  Future<void> Function(String code)? onSave;

  /// Telefonda kayıtlı dili yükler (açılışta, splash sırasında).
  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _apply(AppLang.normalize(p.getString(_key)));
    } catch (_) {}
  }

  /// Kullanıcı seçti: önce hesaba yaz ve yeni dildeki veriyi hazırla ([onSave]), sonra uygula
  /// ve telefonda sakla. Böylece ekranlar yeni dilde verisi hazır kurulur, kartlar yeniden yüklenmez.
  Future<void> setLocale(Locale locale) async {
    final code = AppLang.normalize(locale.languageCode);
    if (code == AppLang.code) return;
    try {
      await onSave?.call(code);
    } catch (_) {}
    _apply(code);
    await _store(code);
  }

  /// Hesaptaki dil (girişte /me'den): farklıysa uygula; hesaba geri yazmaz.
  Future<void> applyAccount(String? code) async {
    if (code != 'tr' && code != 'en') return;
    if (code == AppLang.code) return;
    _apply(code!);
    await _store(code);
  }

  void _apply(String code) {
    AppLang.notifier.value = code;
    value = Locale(code);
  }

  Future<void> _store(String code) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, code);
    } catch (_) {}
  }

  /// Dil adını kendi dilinde göster.
  static String labelFor(Locale locale) => switch (locale.languageCode) {
        'en' => tx('English'),
        _ => 'Türkçe',
      };

  String get currentLabel => labelFor(value);
}

class ArconLocaleScope extends InheritedNotifier<ArconLocaleController> {
  const ArconLocaleScope({super.key, required ArconLocaleController controller, required super.child})
      : super(notifier: controller);

  static ArconLocaleController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArconLocaleScope>()?.notifier;

  static ArconLocaleController of(BuildContext context) {
    final c = maybeOf(context);
    assert(c != null, 'ArconLocaleScope bulunamadı — ArconApp ile sarmalandığından emin ol.');
    return c!;
  }
}

/// Eski kullanım: metnin İngilizcesi yerinde verilir. Yeni kodda [tx] kullan.
abstract final class ArconL10n {
  static String t(BuildContext context, String tr, {String? en, String? fr}) =>
      AppLang.isEn ? (en ?? tx(tr)) : tr;
}
