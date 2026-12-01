import 'package:arcon_club/src/ui/linked_devices_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const code = '0123456789abcdef0123456789abcdef';

  test('yalnızca ARCON web giriş QR biçimleri kabul edilir', () {
    expect(looksLikeArconLoginQr('arcon-login:$code'), isTrue);
    expect(looksLikeArconLoginQr('  ARCON-LOGIN:${code.toUpperCase()} '), isTrue);
    expect(looksLikeArconLoginQr(code), isTrue);
    expect(looksLikeArconLoginQr('https://panel.example/giris?arcon_qr=$code'), isTrue);

    expect(looksLikeArconLoginQr('https://arcon.example/kampanya'), isFalse);
    expect(looksLikeArconLoginQr('arcon-login:kisa'), isFalse);
    expect(looksLikeArconLoginQr('WIFI:S:ofis;T:WPA;P:12345678;;'), isFalse);
    expect(looksLikeArconLoginQr(''), isFalse);
  });

  test('LinkedDevice.fromJson sunucu alanlarını okur', () {
    final d = LinkedDevice.fromJson({
      'id': 42,
      'name': 'Chrome · Mac',
      'platform': 'Web',
      'last_seen_label': '5 dk önce',
      'this_device': false,
    });
    expect(d.id, '42');
    expect(d.name, 'Chrome · Mac');
    expect(d.platform, 'Web');
    expect(d.lastSeenLabel, '5 dk önce');
    expect(d.thisDevice, isFalse);

    expect(LinkedDevice.fromJson({'id': 1, 'device_name': 'iPhone', 'this_device': true}).thisDevice, isTrue);
  });
}
