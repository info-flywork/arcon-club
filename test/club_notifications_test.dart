import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/ui/club/club_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

Map<String, Object> _n(String key, String title, String group, {bool read = false, String cat = 'anket', String path = ''}) => {
      'key': key, 'cat': cat, 'cat_label': 'Anketler', 'icon': '', 'kicker': 'ARCON SCORE', 'title': title, 'text': 'Açıklama',
      'path': path, 'cta': '', 'at': '', 'when': '1 saat önce', 'group': group, 'read': read,
    };

/// Bildirimler sayfası — webdeki bildirim merkeziyle aynı liste (api/v1/notifications)
void main() {
  late List<http.Request> posts;

  Future<void> pump(WidgetTester t) async {
    posts = [];
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          if (req.method == 'POST') {
            posts.add(req);
            return _json({'ok': true, 'unread': 0});
          }
          return _json({
            'ok': true,
            'unread': 2,
            'items': [
              _n('score-1', 'Yemek tercihi anketi', 'Bugün'),
              _n('academy-1', 'Bu haftanın hedefi', 'Bugün', cat: 'academy'),
              _n('mag-1', 'Yeni sayı çıktı', 'Bu hafta', read: true, cat: 'haber'),
            ],
          });
        }),
      ),
      store: MemoryTokenStore(),
    );
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return; // test yazı tipi (Ahem) geniş
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.binding.setSurfaceSize(const Size(430, 1600));
    await t.pumpWidget(MaterialApp(home: ClubNotificationsScreen(session: s, config: const ArconAppConfig(appKey: 'club', title: 'ARCON CLUB'))));
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('gruplar, okunmamış sekmesi ve tümünü okundu işaretle', (t) async {
    await pump(t);
    expect(find.text('Bildirimler'), findsOneWidget);
    // Webdeki gibi tarih grupları (bölüm başlıkları büyük harf)
    expect(find.text('BUGÜN'), findsOneWidget);
    expect(find.text('BU HAFTA'), findsOneWidget);
    expect(find.text('Yemek tercihi anketi'), findsOneWidget);
    expect(find.text('Yeni sayı çıktı'), findsOneWidget);
    expect(find.text('Okunmamış (2)'), findsOneWidget);

    // Okunmamış sekmesi: okunmuş haber gizlenir
    await t.tap(find.text('Okunmamış (2)'));
    await t.pump();
    expect(find.text('Yeni sayı çıktı'), findsNothing);
    expect(find.text('Yemek tercihi anketi'), findsOneWidget);

    // Tümünü okundu işaretle → sunucuya readall, okunmamış kalmaz
    await t.tap(find.text('Tümünü okundu işaretle'));
    await t.pump(const Duration(milliseconds: 200));
    expect(jsonDecode(posts.single.body)['action'], 'readall');
    expect(find.text('Hepsini okudun'), findsOneWidget);
  });

  testWidgets('dokununca okundu işaretlenir', (t) async {
    await pump(t);
    await t.tap(find.text('Yemek tercihi anketi'));
    await t.pump(const Duration(milliseconds: 200));
    final body = jsonDecode(posts.single.body) as Map<String, dynamic>;
    expect(body['action'], 'read');
    expect(body['key'], 'score-1');
    expect(find.text('Okunmamış (1)'), findsOneWidget);
  });
}
