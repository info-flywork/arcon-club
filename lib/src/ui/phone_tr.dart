import 'package:flutter/services.dart';

/// Türkiye cep telefonu girişi — webdeki assets/phone-tr.js'in aynısı.
/// Sadece rakam, baştaki 0 / +90 zorunlu değil; görünüm: 533 123 45 67 (10 hane, 5 ile başlar).
abstract final class PhoneTR {
  static String digits(String raw) {
    var d = raw.replaceAll(RegExp(r'\D+'), '');
    if (d.startsWith('90') && d.length >= 12) d = d.substring(2);
    if (d.startsWith('0')) d = d.substring(1);
    if (d.isNotEmpty && d[0] != '5') {
      // Yapıştırılan metinde 5'ten önceki çöpleri at
      final i = d.indexOf('5');
      d = i >= 0 ? d.substring(i) : '';
    }
    return d.length > 10 ? d.substring(0, 10) : d;
  }

  static String format(String raw) {
    final d = digits(raw);
    if (d.length <= 3) return d;
    if (d.length <= 6) return '${d.substring(0, 3)} ${d.substring(3)}';
    if (d.length <= 8) return '${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6)}';
    return '${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6, 8)} ${d.substring(8)}';
  }
}

/// Yazarken 533 123 45 67 biçimine getirir; imleç, önündeki rakam sayısına göre korunur.
class PhoneTRFormatter extends TextInputFormatter {
  const PhoneTRFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final next = PhoneTR.format(newValue.text);
    if (next == newValue.text) return newValue;
    final caret = newValue.selection.isValid ? newValue.selection.extentOffset.clamp(0, newValue.text.length) : newValue.text.length;
    final digitsBefore = PhoneTR.digits(newValue.text.substring(0, caret)).length;
    var pos = 0, seen = 0;
    while (pos < next.length && seen < digitsBefore) {
      if (RegExp(r'\d').hasMatch(next[pos])) seen++;
      pos++;
    }
    return TextEditingValue(text: next, selection: TextSelection.collapsed(offset: pos));
  }
}
