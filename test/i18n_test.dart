import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/i18n/en_strings.dart';
import 'package:arcon_club/src/i18n/i18n.dart';
import 'package:arcon_club/src/ui/club/club_profile.dart';
import 'package:arcon_club/src/ui/locale_scope.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLang.notifier.value = 'tr';
  });
  tearDown(() => AppLang.notifier.value = 'tr');

  group('tx', () {
    test('Türkçede metin aynen döner, İngilizcede sözlükten', () {
      expect(tx('Kaydet'), 'Kaydet');
      AppLang.notifier.value = 'en';
      expect(tx('Kaydet'), 'Save');
    });

    test('yer tutucular iki dilde de doldurulur', () {
      expect(tx('{0} kullanıcı', [3]), '3 kullanıcı');
      AppLang.notifier.value = 'en';
      expect(tx('{0} kullanıcı', [3]), '3 users');
    });

    test('sözlükte olmayan metin Türkçe kalır (uygulama bozulmaz)', () {
      AppLang.notifier.value = 'en';
      expect(tx('Sözlükte olmayan bir cümle {0}', ['x']), 'Sözlükte olmayan bir cümle x');
    });

    test('sözlükteki her çeviri yer tutucuları ve satır sonlarını korur', () {
      final ph = RegExp(r'\{\d+\}');
      for (final e in kEnStrings.entries) {
        final a = ph.allMatches(e.key).map((m) => m[0]).toList()..sort();
        final b = ph.allMatches(e.value).map((m) => m[0]).toList()..sort();
        expect(b, a, reason: e.key);
        expect('\n'.allMatches(e.value).length, '\n'.allMatches(e.key).length, reason: e.key);
      }
    });
  });

  group('ArconLocaleController', () {
    test('kullanıcı seçince uygulanır, telefonda saklanır ve hesaba yazılır', () async {
      final c = ArconLocaleController();
      final saved = <String>[];
      c.onSave = (code) async => saved.add(code);
      await c.setLocale(const Locale('en'));
      expect(AppLang.code, 'en');
      expect(saved, ['en']);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('arcon-locale'), 'en');
    });

    test('hesaptaki dil uygulanır ama hesaba geri yazılmaz', () async {
      final c = ArconLocaleController();
      final saved = <String>[];
      c.onSave = (code) async => saved.add(code);
      await c.applyAccount('en');
      expect(AppLang.code, 'en');
      expect(saved, isEmpty);
      await c.applyAccount(''); // hiç seçilmemiş: değişmez
      expect(AppLang.code, 'en');
    });

    test('telefonda kayıtlı dil açılışta yüklenir', () async {
      SharedPreferences.setMockInitialValues({'arcon-locale': 'en'});
      await ArconLocaleController().load();
      expect(AppLang.code, 'en');
    });
  });

  test('API istekleri uygulama dilini X-Arcon-Lang ile bildirir', () async {
    final seen = <String?>[];
    final api = ArconApi(
      baseUrl: 'https://x.test/app/',
      appKey: 'club',
      client: MockClient((req) async {
        seen.add(req.headers['X-Arcon-Lang']);
        return _json({'ok': true, 'user': {'id': 1, 'username': 'a', 'email': '', 'role_id': 1, 'role_name': '', 'lang': 'en'}});
      }),
    );
    AppLang.notifier.value = 'en';
    final u = await api.me(force: true);
    expect(seen.last, 'en');
    expect(u.lang, 'en');
  });

  testWidgets('İngilizce modda profil ekranı İngilizce görünür', (t) async {
    final store = MemoryTokenStore();
    await store.write('arc_x');
    const user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': false, 'is_beta': false};
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me') || p.endsWith('/profile')) return _json({'ok': true, 'user': user});
          if (p.endsWith('/modules')) return _json({'ok': true, 'modules': []});
          return _json({'ok': true});
        }),
      ),
      store: store,
    );
    await s.restore();
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.binding.setSurfaceSize(const Size(430, 3000));

    AppLang.notifier.value = 'en';
    await t.pumpWidget(ArconThemeScope(
      controller: ArconThemeController(),
      child: ArconLocaleScope(
        controller: ArconLocaleController(),
        child: MaterialApp(
          home: Scaffold(body: ClubProfile(session: s, config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB'))),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));

    expect(find.text('Profile'), findsWidgets);
    expect(find.text('Profil'), findsNothing);
    expect(find.text(kEnStrings['Şifre değiştir']!), findsOneWidget);
    expect(find.text('Şifre değiştir'), findsNothing);
    expect(find.text('EN'), findsOneWidget); // dil seçici
  });

  testWidgets('dil değişince uygulama yeni dille baştan kurulur (sistem metinleri dahil)', (t) async {
    final s = SessionController(
      api: ArconApi(baseUrl: 'https://x.test/app/', appKey: 'club', client: MockClient((_) async => _json({'ok': false}))),
      store: MemoryTokenStore(), // token yok → giriş ekranı
    );
    await s.restore();
    await t.pumpWidget(ArconApp(config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB'), session: s));
    await t.pump(const Duration(seconds: 2)); // splash
    await t.pump();
    final before = t.element(find.byType(Scaffold).first);
    expect(Localizations.localeOf(before).languageCode, 'tr');

    AppLang.notifier.value = 'en';
    await t.pump();
    final after = t.element(find.byType(Scaffold).first);
    expect(Localizations.localeOf(after).languageCode, 'en');
    expect(identical(before, after), isFalse); // ekran yeniden kuruldu
    expect(MaterialLocalizations.of(after).cancelButtonLabel, 'Cancel');
  });
}
