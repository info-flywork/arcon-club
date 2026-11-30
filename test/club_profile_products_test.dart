import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/ui/club/club_profile.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': true, 'is_beta': true};
Map<String, Object> _mod(String key, String title) =>
    {'key': key, 'title': title, 'group': 'main', 'icon': '', 'render': 'webview', 'path': key, 'url': ''};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

/// Profildeki "Arcon'un diğer ürünleri" (WhatsApp'taki "Meta'nın diğer ürünleri" gibi)
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('sunucunun açtığı ürünler sırayla görünür; ARCONNECT her zaman başta', (t) async {
    final store = MemoryTokenStore();
    await store.write('arc_x');
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me')) return _json({'ok': true, 'user': _user});
          if (p.endsWith('/modules')) {
            // ARCONNECT bilerek yok; SCORE yetkisi yok (gönderilmedi)
            return _json({'ok': true, 'modules': [_mod('mag', 'ARCON MAG'), _mod('people', 'ARCON PEOPLE'), _mod('ai_hub', 'ARCON AI'), _mod('todo', 'ARCON TO-DO')]});
          }
          if (p.endsWith('/profile')) return _json({'ok': true, 'user': _user});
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
    await t.binding.setSurfaceSize(const Size(430, 3000));
    await t.pumpWidget(ArconThemeScope(
      controller: ArconThemeController(),
      child: MaterialApp(
        home: Scaffold(body: ClubProfile(session: s, config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB'))),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));

    expect(find.text("Arcon'un diğer ürünleri"), findsOneWidget);
    final names = ['ARCONNECT', 'ARCON AI', 'People', 'To-Do', 'Mag'];
    for (final n in names) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Score'), findsNothing); // yetkisi olmayan görmez
    // Yana kaymaz, satır satır: 4 sütun → ilk satırda 4 ürün, Mag alt satırın başında
    final pos = [for (final n in names) t.getTopLeft(find.text(n))];
    for (var i = 1; i < 4; i++) {
      expect(pos[i].dy, pos[0].dy);
      expect(pos[i].dx, greaterThan(pos[i - 1].dx));
    }
    expect(pos[4].dy, greaterThan(pos[0].dy));
    expect(find.byType(GridView), findsOneWidget);
  });
}
