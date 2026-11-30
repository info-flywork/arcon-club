import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/helpdesk/helpdesk_screens.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': true, 'is_beta': true};

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

/// Web Helpdesk ile eşitlik: kategori gerçekten gider, yönetici ataması, atanmamış etiketi, @etiket → mention_ids.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(SessionController, List<String>)> session() async {
    final posts = <String>[];
    final store = MemoryTokenStore();
    await store.write('arc_x');
    final s = SessionController(
      api: ArconApi(
        baseUrl: 'https://x.test/app/',
        appKey: 'club',
        client: MockClient((req) async {
          final p = req.url.path;
          final view = req.url.queryParameters['view'];
          if (p.endsWith('/me')) return _json({'ok': true, 'user': _user});
          if (p.endsWith('/modules')) return _json({'ok': true, 'modules': []});
          if (p.endsWith('/helpdesk') && req.method == 'POST') {
            posts.add(utf8.decode(req.bodyBytes, allowMalformed: true));
            return _json({'ok': true, 'id': 9, 'status': 'open'});
          }
          if (view == 'meta') {
            return _json({
              'ok': true,
              'is_admin': true,
              'categories': ['Hata / Bug', 'Şikayet'],
              'priorities': [
                {'key': 'medium', 'label': 'Orta'},
              ],
              'statuses': [
                {'key': 'open', 'label': 'Açık'},
              ],
              'projects': [],
              'assignable': [
                {'id': 6, 'username': 'Birol AYDOĞAN'},
              ],
            });
          }
          if (view == 'ticket') {
            return _json({
              'ok': true,
              'is_admin': true,
              'ticket': {
                'id': 9,
                'subject': 'Giriş sorunu',
                'status': 'open',
                'status_label': 'Açık',
                'priority_label': 'Orta',
                'owner': 'Cem',
                'assignees': '',
                'assignee_ids': [],
                'responsible_admin': 'anilcan',
                'created_at': '2026-11-30T10:00:00+03:00',
              },
              'messages': [
                {'id': 1, 'user': 'Cem', 'mine': false, 'staff': false, 'body': 'Açılmıyor', 'at': '2026-11-30T10:00:00+03:00'},
                {'id': 2, 'user': 'anilcan', 'mine': true, 'staff': true, 'body': 'Bakıyorum', 'at': '2026-11-30T10:05:00+03:00', 'can_edit': true},
              ],
              'files': [],
              'assignable': [
                {'id': 6, 'username': 'Birol AYDOĞAN'},
              ],
              'mentionable': [
                {'id': 6, 'username': 'Birol AYDOĞAN'},
                {'id': 7, 'username': 'Cem Ak'},
              ],
            });
          }
          return _json({
            'ok': true,
            'is_admin': true,
            'counts': {'active': 1, 'answered': 0, 'closed': 0},
            'tickets': [
              {'id': 9, 'subject': 'Giriş sorunu', 'status': 'open', 'status_label': 'Açık', 'priority_label': 'Orta', 'unassigned': true, 'messages': 1},
            ],
          });
        }),
      ),
      store: store,
    );
    await s.restore();
    return (s, posts);
  }

  Widget app(SessionController s, Widget home) => ArconThemeScope(controller: ArconThemeController(), child: MaterialApp(home: home));

  void quietOverflow() {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return; // test yazı tipi (Ahem) geniş
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
  }

  testWidgets('liste: Atanmamış etiketi; yeni talep görünen kategoriyle ve atanan kişiyle gider', (t) async {
    quietOverflow();
    await t.binding.setSurfaceSize(const Size(900, 2400));
    final (s, posts) = await session();
    const cfg = ArconAppConfig(appKey: 'club', title: 'ARCON CLUB');
    await t.pumpWidget(app(s, HelpdeskHomeScreen(session: s, config: cfg)));
    await t.pumpAndSettle();
    expect(find.text('Atanmamış'), findsOneWidget);

    await t.tap(find.text('Yeni talep'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Rapor açılmıyor');
    await t.enterText(find.byType(TextField).last, 'Rapor ekranı boş geliyor');
    await t.tap(find.text('Kendim (boş bırakırsan)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Birol AYDOĞAN').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Talebi gönder'));
    await t.pumpAndSettle();

    final body = posts.first;
    expect(body, contains('Hata / Bug')); // dokunulmadan görünen ilk kategori
    expect(body, contains('name="assigned_to"'));
    expect(RegExp(r'name="assigned_to"\r\n\r\n6').hasMatch(body), isTrue);
  });

  testWidgets('detay: @ ile kişi etiketle, mention_ids gider; kendi mesajında düzenle/sil', (t) async {
    quietOverflow();
    await t.binding.setSurfaceSize(const Size(900, 2400));
    final (s, posts) = await session();
    const cfg = ArconAppConfig(appKey: 'club', title: 'ARCON CLUB');
    await t.pumpWidget(app(s, HelpdeskTicketScreen(session: s, config: cfg, id: 9)));
    await t.pumpAndSettle();

    expect(find.text('Sorumlu admin'), findsOneWidget);
    expect(find.text('Düzenle / sil'), findsOneWidget); // yalnız kendi mesajında
    expect(find.text('Değiştir'), findsOneWidget); // yönetici ataması

    final field = find.byType(TextField).last;
    await t.enterText(field, 'Selam @bir');
    await t.pumpAndSettle();
    await t.tap(find.text('Birol AYDOĞAN'));
    await t.pumpAndSettle();
    final ctrl = (t.widget<TextField>(field)).controller!;
    expect(ctrl.text, 'Selam @Birol AYDOĞAN ');

    await t.tap(find.byIcon(Icons.arrow_upward_rounded));
    await t.pumpAndSettle();
    expect(posts.last, contains('name="mention_ids"'));
    expect(RegExp(r'name="mention_ids"\r\n\r\n6').hasMatch(posts.last), isTrue);
  });
}
