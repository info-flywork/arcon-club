import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:arcon_club/src/admin/admin_screens.dart';
import 'package:arcon_club/src/ui/home_screen.dart' show LucideModuleIcon;
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {
  'id': 2,
  'username': 'anilcan',
  'email': '',
  'role_id': 1,
  'role_name': 'Admin',
  'is_admin': true,
  'is_beta': true,
};

http.Response _json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

/// Webdeki Loglar ile aynı liste: filtreler alttan açılan sayfada seçilir ve sunucuya webdeki parametrelerle gider.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(SessionController, List<Map<String, String>>)> session() async {
    final calls = <Map<String, String>>[];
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
          final q = req.url.queryParameters;
          if (q['view'] == 'logs_detail') {
            calls.add(q);
            return _json({
              'ok': true,
              'detail': {
                'title': 'Dior ÜTS sohbeti',
                'module': 'Dior ÜTS',
                'source': 'uts',
                'kind': 'belge + sohbet',
                'user': 'Furkan',
                'at': '2026-12-01T11:26:21+03:00',
                'ip': '159.146.1.1',
                'stats': [
                  {'label': 'Harcanan süre', 'value': '35 sn'},
                  {'label': 'Mesaj sayısı', 'value': '2'},
                ],
                'summary': '**Etiket hazırlandı**',
                'messages': [
                  {'role': 'user', 'text': 'Bu etiketi hazırla', 'at': '2026-12-01T11:25:46+03:00', 'files': [], 'images': [], 'videos': []},
                  {
                    'role': 'assistant',
                    'text': 'Etiket hazırlandı, dosya ekte.',
                    'files': [
                      {'name': 'etiket.docx', 'url': 'https://x.test/etiket.docx'},
                    ],
                  },
                ],
                'blocks': [],
              },
            });
          }
          if (q['view'] == 'logs_all') {
            calls.add(q);
            final source = (q['source'] ?? '')
                .split(',')
                .where((e) => e.isNotEmpty)
                .toList();
            final marka = (q['marka'] ?? '')
                .split(',')
                .where((e) => e.isNotEmpty)
                .toList();
            return _json({
              'ok': true,
              'items': [
                {
                  'user': 'Furkan',
                  'source': 'm43',
                  'icon_svg': '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M4 4h16v16H4z" stroke="#000" fill="none"/></svg>',
                  'module': source.contains('decl') ? 'Deklarasyon' : 'ARCON AI',
                  'kind': 'belge + sohbet',
                  'title': 'Bütçe modülü analizi',
                  'model': 'claude',
                  'input': 'Bütçe kalemlerini incele',
                  'output': 'Not aldım.',
                  'input_files': [
                    {'name': 'butce.xlsx', 'url': 'https://x.test/butce.xlsx'},
                  ],
                  'messages': 25,
                  'duration_secs': 61500,
                  'at': '2026-12-01T11:26:21+03:00',
                  'detail_path': 'log_record_detail.php?src=uts&id=5',
                },
              ],
              'total': 1,
              'page': 1,
              'pages': 1,
              'filters': {
                'modules': [
                  {
                    'key': 'uts',
                    'label': 'ÜTS Modülleri',
                    'icon': '💬',
                    'optional': false,
                  },
                  {
                    'key': 'decl',
                    'label': 'Deklarasyon',
                    'icon': '📄',
                    'optional': false,
                  },
                  {
                    'key': 'sys',
                    'label': 'Sistem',
                    'icon': '⚙️',
                    'optional': true,
                  },
                ],
                'brands': ['Dior', 'Sisley'],
                'sorts': [
                  {'key': 'date_desc', 'label': 'Tarih (yeni → eski)'},
                  {'key': 'name_asc', 'label': 'Kullanıcı (A → Z)'},
                ],
              },
              'selected': {
                'source': source,
                'marka': marka,
                'sort': q['sort'] ?? 'date_desc',
                'q': q['q'] ?? '',
              },
            });
          }
          return _json({'ok': true});
        }),
      ),
      store: store,
    );
    await s.restore();
    return (s, calls);
  }

  Widget app(Widget home) => ArconThemeScope(
    controller: ArconThemeController(),
    child: MaterialApp(home: home),
  );

  void quietOverflow() {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed'))
        return; // test yazı tipi (Ahem) geniş
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
  }

  testWidgets(
    'liste webdeki gibi gelir; filtre sayfasında seçilen modül, marka ve sıralama sunucuya gider',
    (t) async {
      quietOverflow();
      t.view.physicalSize = const Size(900, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (s, calls) = await session();
      await t.pumpWidget(app(AdminLogsScreen(session: s)));
      await t.pumpAndSettle();

      expect(calls.single['sort'], 'date_desc');
      expect(calls.single.containsKey('source'), isFalse);
      expect(find.text('Furkan'), findsOneWidget);
      // Alanlar ayrı ayrı: modül · tür, başlık, istek/sonuç, dosya, model, mesaj ve okunur süre
      expect(find.text('ARCON AI · belge + sohbet'), findsOneWidget);
      // Modül ikonu Modüller sayfasındakiyle aynı bileşen (sunucudaki Lucide SVG)
      expect(find.byType(LucideModuleIcon), findsOneWidget);
      expect(find.text('Bütçe modülü analizi'), findsOneWidget);
      expect(find.text('Bütçe kalemlerini incele'), findsOneWidget);
      expect(find.text('butce.xlsx'), findsOneWidget);
      expect(find.text('claude'), findsOneWidget);
      expect(find.text('25 mesaj'), findsOneWidget);
      expect(find.text('17 sa 5 dk'), findsOneWidget);

      // Filtreler alttan açılan sayfada
      await t.tap(find.byIcon(Icons.tune_rounded));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600)); // marka logoları ağdan yüklenir (testte yüklenmez)
      expect(find.text('Filtreler'), findsWidgets);
      await t.tap(find.text('Kullanıcı (A → Z)'));
      await t.tap(find.text('Deklarasyon'));
      await t.tap(find.text('Sistem'));
      await t.tap(find.text('Sisley'));
      await t.pump();
      await t.tap(find.text('Uygula'));
      await t.pumpAndSettle();

      final last = calls.last;
      expect(last['sort'], 'name_asc');
      expect(last['source']!.split(','), unorderedEquals(['decl', 'sys']));
      expect(last['marka'], 'Sisley');
      // Seçili filtreler çip olarak görünür; "Temizle" hepsini kaldırır
      expect(find.text('2 modül'), findsOneWidget);
      expect(find.text('Sisley'), findsOneWidget);

      await t.tap(find.text('Temizle'));
      await t.pumpAndSettle();
      expect(calls.last.containsKey('source'), isFalse);
      expect(calls.last.containsKey('marka'), isFalse);
      expect(calls.last['sort'], 'date_desc');

      // Kayda dokununca detay uygulamada açılır (web'e gitmez): üst bilgi, istatistik, AI özeti, konuşma ve dosya
      await t.tap(find.text('Furkan'));
      await t.pumpAndSettle();
      expect(find.byType(LogDetailScreen), findsOneWidget);
      expect(calls.last['view'], 'logs_detail');
      expect(calls.last['path'], 'log_record_detail.php?src=uts&id=5');
      expect(find.text('Dior ÜTS sohbeti'), findsOneWidget);
      expect(find.text('35 sn'), findsOneWidget);
      expect(find.text('159.146.1.1'), findsOneWidget);
      expect(find.textContaining('Etiket hazırlandı'), findsWidgets);
      expect(find.text('Bu etiketi hazırla'), findsOneWidget);
      expect(find.text('etiket.docx'), findsOneWidget);
    },
  );
}
