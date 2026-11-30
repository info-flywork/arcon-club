import 'package:flutter/foundation.dart';

import 'en_strings.dart';

/// Uygulama dili: `tr` ya da `en`.
///
/// Metinler kodda Türkçe yazılır ve [tx] ile sarılır; İngilizcede [kEnStrings] sözlüğünden çevrilir.
/// Sözlükte olmayan metin Türkçe kalır (eksik çeviri uygulamayı bozmaz).
/// Değişkenli metinler yer tutucuyla yazılır: `tx('{0} gün önce', [n])`.
abstract final class AppLang {
  static final ValueNotifier<String> notifier = ValueNotifier('tr');

  static String get code => notifier.value;
  static bool get isEn => notifier.value == 'en';

  static const supported = ['tr', 'en'];

  static String normalize(String? code) => code == 'en' ? 'en' : 'tr';
}

/// Türkçe metni uygulama diline çevirir. [args] `{0}`, `{1}`… yer tutucularına yazılır.
String tx(String tr, [List<Object?> args = const []]) {
  var s = AppLang.isEn ? (kEnStrings[tr] ?? tr) : tr;
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i] ?? ''}');
  }
  return s;
}
