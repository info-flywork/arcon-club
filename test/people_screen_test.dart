import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/people/people_screen.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': true, 'is_beta': true};

Map<String, Object?> _p(int id, String name, String dept, String deptLabel, String title, String brand) => {
  'id': id,
  'roster_id': id + 100,
  'name': name,
  'initials': name.substring(0, 1),
  'department': dept,
  'department_label': deptLabel,
  'title': title,
  'brand': brand.toUpperCase(),
  'brand_label': brand,
  'email': '${name.split(' ').first.toLowerCase()}@x.test',
  'phone': '533 000 00 0$id',
  'phones': ['533 000 00 0$id'],
  'about': '$name hakkında',
  'status': 'offline',
  'avatar_url': null,
  'is_me': false,
};

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

/// Webdeki People: marka süzgeci, A–Z / Z–A, profil (Hakkında, ekip, modüller).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('marka süzgeci, sıralama ve profil', (t) async {
    final store = MemoryTokenStore();
    await store.write('arc_x');
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me')) return _json({'ok': true, 'user': _user});
          if (p.endsWith('/modules')) return _json({'ok': true, 'modules': []});
          if (p.endsWith('/people')) {
            if (req.url.queryParameters['view'] == 'profile') {
              return _json({
                'ok': true,
                'modules': [
                  {'name': 'ARCON MAG', 'path': 'arcon-mag'},
                ],
              });
            }
            return _json({
              'ok': true,
              'people': [
                _p(3, 'Ayşe Kaya', 'PAZARLAMA', 'Pazarlama', 'Marka Müdürü', 'Sensai'),
                _p(4, 'Burak Demir', 'PAZARLAMA', 'Pazarlama', 'Uzman', 'Dior'),
                _p(5, 'Cem Ak', 'SATIŞ', 'Satış', 'Temsilci', ''),
              ],
              'departments': ['PAZARLAMA', 'SATIŞ'],
              'department_labels': {'PAZARLAMA': 'Pazarlama', 'SATIŞ': 'Satış'},
              'brands': ['Dior', 'Sensai'],
              'can_talk': true,
            });
          }
          return _json({'ok': true});
        }),
      ),
      store: store,
    );
    await s.restore();

    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return; // test yazı tipi (Ahem) geniş
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    // Geniş yüzey: tüm departman + marka çipleri aynı anda görünsün
    await t.binding.setSurfaceSize(const Size(2400, 2000));
    await t.pumpWidget(
      ArconThemeScope(
        controller: ArconThemeController(),
        child: MaterialApp(
          home: PeopleScreen(session: s, config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB')),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));

    // Departman etiketi düzgün yazımla, marka satırı "Pazarlama · Sensai"
    expect(find.text('Pazarlama · Sensai'), findsOneWidget);
    expect(find.text('PAZARLAMA'), findsOneWidget); // çip (trUpper)

    // Marka süzgeci: yalnızca Dior
    await t.tap(find.text('DİOR'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Burak Demir'), findsOneWidget);
    expect(find.text('Ayşe Kaya'), findsNothing);
    await t.tap(find.text('DİOR')); // ikinci dokunuş kaldırır
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Ayşe Kaya'), findsOneWidget);

    // Z–A
    await t.tap(find.text('A–Z'));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.getTopLeft(find.text('Cem Ak')).dy, lessThan(t.getTopLeft(find.text('Ayşe Kaya')).dy));

    // Profil
    await t.tap(find.text('Ayşe Kaya'));
    await t.pumpAndSettle();
    expect(find.text('Ayşe Kaya hakkında'), findsOneWidget);
    expect(find.text('Ekibinden Kişiler'), findsOneWidget);
    expect(find.text('ARCON MAG'), findsOneWidget);
    expect(find.text('Mesaj gönder'), findsOneWidget);

    // Departmanı gör → liste o departmana süzülür
    await t.tap(find.text('Departmanı gör →'));
    await t.pumpAndSettle();
    expect(find.text('Cem Ak'), findsNothing);
    expect(find.text('Burak Demir'), findsOneWidget);
  });
}
