import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/skor/skor_form_editor.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {'id': 2, 'username': 'anilcan', 'email': '', 'role_id': 1, 'role_name': 'Admin', 'is_admin': true, 'is_beta': true};

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

/// Anket editörü: şablondan açılır, soru eklenir, "Taslağı kaydet" web ile aynı biçimde gönderir.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('şablondan başla, soru ekle, taslağı kaydet', (t) async {
    Map<String, dynamic>? saved;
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
          if (p.endsWith('/skor') && req.method == 'POST') {
            saved = (jsonDecode(req.body) as Map).cast<String, dynamic>();
            return _json({'ok': true, 'id': 42, 'published': false});
          }
          if (p.endsWith('/skor') && req.url.queryParameters['view'] == 'form_edit') {
            expect(req.url.queryParameters['template'], 'nabiz');
            return _json({
              'ok': true,
              'form': {
                'id': 0,
                'title': 'Haftalık nabız',
                'description': '',
                'questions': [
                  {'id': 'abcd1234', 'type': 'single', 'title': 'Nasılsın?', 'required': true, 'options': ['İyi', 'Yorgun']},
                ],
                'audience': {'type': 'all', 'depts': [], 'users': []},
                'anonymous': false,
                'template_key': 'nabiz',
                'closes_at': null,
              },
              'types': [
                {'key': 'single', 'label': 'Çoktan seçmeli'},
                {'key': 'scale', 'label': 'Doğrusal ölçek'},
              ],
              'depts': ['PAZARLAMA'],
              'people': [
                {'id': 3, 'name': 'Ayşe', 'dept': 'PAZARLAMA'},
                {'id': 4, 'name': 'Cem', 'dept': 'SATIŞ'},
              ],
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
    await t.binding.setSurfaceSize(const Size(900, 3000));
    await t.pumpWidget(
      ArconThemeScope(
        controller: ArconThemeController(),
        child: MaterialApp(home: SkorFormEditScreen(session: s, template: 'nabiz')),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('Haftalık nabız'), findsOneWidget);
    expect(find.text('Yayınla · 2 kişi'), findsOneWidget); // herkes = 2 kişi

    // Ölçek sorusu ekle
    await t.tap(find.text('Soru ekle'));
    await t.pumpAndSettle();
    await t.tap(find.text('Doğrusal ölçek').last);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Soru').last, 'Puanın?');

    // Hedef: departman
    await t.tap(find.text('Departman').first);
    await t.pumpAndSettle();
    await t.tap(find.text('PAZARLAMA'));
    await t.pumpAndSettle();
    expect(find.text('Yayınla · 1 kişi'), findsOneWidget);

    await t.tap(find.text('Taslağı kaydet'));
    await t.pumpAndSettle();

    expect(saved?['action'], 'form_save');
    expect(saved?['publish'], false);
    final form = (saved!['form'] as Map).cast<String, dynamic>();
    expect(form['template_key'], 'nabiz');
    expect(form['audience'], {'type': 'dept', 'depts': ['PAZARLAMA'], 'users': []});
    final qs = (form['questions'] as List).cast<Map>();
    expect(qs.length, 2);
    expect(qs[0]['id'], 'abcd1234'); // mevcut soru kimliği korunur
    expect(qs[0]['options'], ['İyi', 'Yorgun']);
    expect(qs[1]['type'], 'scale');
    expect(qs[1]['title'], 'Puanın?');
    expect(qs[1]['min'], 1);
    expect(qs[1]['max'], 5);
    expect(qs.every((q) => q.keys.every((k) => !'$k'.startsWith('_'))), isTrue); // yerel alanlar gitmez
    expect(find.text('Taslak kaydedildi'), findsOneWidget);
  });
}
