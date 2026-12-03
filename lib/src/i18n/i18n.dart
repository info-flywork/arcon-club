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

const _trMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

final _trDateLabel = RegExp(
  r'^(\d{1,2})\s+(Ocak|Şubat|Mart|Nisan|Mayıs|Haziran|Temmuz|Ağustos|Eylül|Ekim|Kasım|Aralık)(?:\s+(\d{4}))?$',
  caseSensitive: false,
);

/// API'den gelen "3 Aralık 2026" gibi tarih etiketini uygulama diline çevirir.
/// İngilizcede "December 3, 2026"; Türkçede olduğu gibi kalır. Eşleşmezse [tx].
String txDateLabel(String s) {
  final m = _trDateLabel.firstMatch(s.trim());
  if (m == null) return tx(s);
  final day = int.tryParse(m.group(1)!);
  final monthTr = m.group(2)!;
  final year = m.group(3);
  final monthIdx = _trMonths.indexWhere((x) => x.toLowerCase() == monthTr.toLowerCase());
  if (day == null || monthIdx < 0) return tx(s);
  final month = tx(_trMonths[monthIdx]);
  if (AppLang.isEn) {
    return year != null ? '$month $day, $year' : '$month $day';
  }
  return year != null ? '$day $month $year' : '$day $month';
}
