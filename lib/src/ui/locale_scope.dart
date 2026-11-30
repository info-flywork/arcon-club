import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulama dili (TR / EN / FR). Tercih bu telefonda saklanır.
class ArconLocaleController extends ValueNotifier<Locale> {
  ArconLocaleController() : super(const Locale('tr')) {
    _load();
  }

  static const _key = 'arcon-locale';

  static const supported = <Locale>[
    Locale('tr'),
    Locale('en'),
    Locale('fr'),
  ];

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final code = p.getString(_key);
    final next = supported.firstWhere(
      (l) => l.languageCode == code,
      orElse: () => const Locale('tr'),
    );
    if (value != next) value = next;
  }

  Future<void> setLocale(Locale locale) async {
    final next = supported.firstWhere(
      (l) => l.languageCode == locale.languageCode,
      orElse: () => const Locale('tr'),
    );
    if (value == next) return;
    value = next;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, next.languageCode);
  }

  /// Dil adını kendi dilinde göster.
  static String labelFor(Locale locale) => switch (locale.languageCode) {
        'en' => 'English',
        'fr' => 'Français',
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

/// Siz / ayarlar gibi kısa UI metinleri — dil seçimine göre.
abstract final class ArconL10n {
  static String t(BuildContext context, String tr, {String? en, String? fr}) {
    final code = Localizations.localeOf(context).languageCode;
    return switch (code) {
      'en' => en ?? tr,
      'fr' => fr ?? en ?? tr,
      _ => tr,
    };
  }
}
