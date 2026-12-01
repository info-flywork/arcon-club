import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/ui/login_screen.dart';
import 'package:arcon_club/src/ui/phone_tr.dart';
import 'package:arcon_club/src/auth/install_id.dart';
import 'package:arcon_club/src/auth/phone_verifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': true, 'is_beta': true};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

/// Gerçek SMS göndermeyen sahte Firebase doğrulayıcı
class _FakeVerifier implements PhoneVerifier {
  String? sentTo;
  bool wasReset = false;
  @override
  Future<String?> sendCode(String e164) async {
    sentTo = e164;
    return null;
  }

  @override
  Future<String> verify(String smsCode) async {
    if (smsCode != '123456') throw PhoneVerifyException('Kod hatalı.');
    return 'firebase-id-token';
  }

  @override
  Future<void> reset() async => wasReset = true;
}

/// ARCONNECT'teki giriş ekranının aynısı: kullanıcı adı/şifre, Microsoft, telefon (SMS) ve kayıt.
void main() {
  setUp(() {
    // Kurulum kimliği güvenli depoda; testte bellek içi sahte depo
    FlutterSecureStorage.setMockInitialValues({});
    InstallId.resetForTest();
  });

  late _FakeVerifier verifier;
  late List<http.Request> calls;

  Future<SessionController> pump(WidgetTester t) async {
    calls = [];
    // Test yazı tipinde (Ahem) her harf kare çizilir; gerçek yazı tipinde sığan satırlar taşmış görünür.
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          calls.add(req);
          final p = req.url.path;
          if (p.endsWith('/phone_check')) return _json({'ok': true, 'e164': '+905331234567'});
          if (p.endsWith('/phone_firebase')) return _json({'ok': true, 'token': 'arc_phone', 'user': _user});
          if (p.endsWith('/modules')) return _json({'ok': true, 'modules': []});
          return _json({'ok': false, 'error': {'code': 'x', 'message': 'x'}}, 404);
        }),
      ),
      store: MemoryTokenStore(),
    );
    await t.binding.setSurfaceSize(const Size(430, 932));
    await t.pumpWidget(MaterialApp(
      locale: const Locale('tr'),
      supportedLocales: const [Locale('tr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: LoginScreen(config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB'), session: s, phoneVerifier: verifier = _FakeVerifier()),
    ));
    await t.pump(const Duration(seconds: 1));
    return s;
  }

  testWidgets('ARCONNECT ile aynı giriş seçenekleri görünür', (t) async {
    await pump(t);
    expect(find.text('ARCON CLUB'), findsOneWidget);
    expect(find.text('Arcon Kozmetik Dijital Kültür Platformu'), findsOneWidget);
    expect(find.text('Kullanıcı adı veya e-posta'), findsOneWidget);
    expect(find.text('Microsoft hesabı ile giriş yap'), findsOneWidget);
    expect(find.text('Telefon numarası ile giriş yap'), findsOneWidget);
    expect(find.text('Kayıt ol'), findsOneWidget);
  });

  test('telefon biçimlendirici webdeki ile aynı', () {
    expect(PhoneTR.format('05305282918'), '530 528 29 18');
    expect(PhoneTR.format('+90 530 528 29 18'), '530 528 29 18');
    expect(PhoneTR.format('5305'), '530 5');
    expect(PhoneTR.format('abc5301'), '530 1');
    expect(PhoneTR.digits('0530 528 29 18 99'), '5305282918');
  });

  testWidgets('telefonla giriş: kod iste, kodla giriş yap', (t) async {
    final s = await pump(t);
    await t.tap(find.text('Telefon numarası ile giriş yap'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'Cep telefonu'), '05331234567');
    await t.tap(find.text('Kod gönder'));
    await t.pump(const Duration(milliseconds: 300));
    // Önce ARCON'da numara kontrolü, sonra Firebase SMS'i (+90 biçiminde)
    expect(calls.last.url.path, endsWith('/phone_check'));
    expect(jsonDecode(calls.last.body)['phone'], '05331234567');
    expect(verifier.sentTo, '+905331234567');
    expect(find.text('533 123 45 67 numarasına 6 haneli kod gönderildi.'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextField, 'SMS kodu'), '123456');
    await t.tap(find.widgetWithText(FilledButton, 'Giriş yap'));
    await t.pump(const Duration(milliseconds: 300));
    final login = calls.firstWhere((r) => r.url.path.endsWith('/phone_firebase'));
    final body = jsonDecode(login.body) as Map<String, dynamic>;
    expect(body['id_token'], 'firebase-id-token');
    expect(body['app'], 'club');
    expect(body['install_id'], matches(RegExp(r'^[0-9a-f]{32}$'))); // aynı kurulumun eski oturumu kapansın diye
    expect(verifier.wasReset, isTrue); // Firebase oturumu kapatıldı
    // webdeki gibi biçimlendirildi
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'Cep telefonu')).controller!.text, '533 123 45 67');
    expect(s.status, SessionStatus.signedIn);
  });
}
