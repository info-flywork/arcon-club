import 'package:arcon_club/arcon_core.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:arcon_club/src/i18n/i18n.dart';
import 'package:arcon_club/src/ui/club/club_home_v2.dart';
import 'package:arcon_club/src/ui/theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _p(String key, String module, String name, String short, {int badge = 0}) => {
      'key': key,
      'module_key': module,
      'name': name,
      'short': short,
      'cta': '$name aç',
      'description': '$name açıklaması',
      'points': ['bir', 'iki', 'üç'],
      'summary': '$name ile <b>kalın</b> metin',
      'badge': badge,
      'bg': '#e6f3ea',
      'accent': '#15803d',
      'photo_url': null,
    };

/// Sunucunun gönderdiği sırayla (slider sırası) ürünler
final _json = {
  'v2': true,
  'order': ['talk', 'todo', 'ai', 'people', 'mag', 'idea', 'akademi', 'feedback', 'skor', 'search'],
  'products': [
    _p('ai', 'ai_hub', 'ARCON AI', 'AI'),
    _p('talk', 'arconnect', 'ARCONNECT', 'NECT'),
    _p('people', 'people', 'ARCON PEOPLE', 'PEOPLE'),
    _p('todo', 'todo', 'ARCON TO-DO', 'TO-DO'),
    _p('mag', 'mag', 'ARCON MAG', 'MAG', badge: 3),
    _p('akademi', 'akademi', 'ARCON ACADEMY', 'ACADEMY'),
    _p('idea', 'idea', 'ARCON IDEA', 'IDEA'),
  ],
};

Widget _wrap(Widget child) => ArconThemeScope(
      controller: ArconThemeController(),
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLang.notifier.value = 'tr';
  });

  test('home verisi okunur: renkler, sıra, fotoğraf yok', () {
    final d = DashboardData.fromJson({'home': _json});
    expect(d.home, isNotNull);
    expect(d.home!.products.length, 7);
    expect(d.home!.order.first, 'talk');
    final mag = d.home!.products.firstWhere((p) => p.key == 'mag');
    expect(mag.badge, 3);
    expect(mag.accent, const Color(0xFF15803D));
    expect(mag.photoUrl, isNull);
    expect(DashboardData.fromJson({}).home, isNull); // eski sunucu / önizleme dışı kullanıcı
  });

  testWidgets('ızgara: Benim sıram sabit sırada, A–Z ürün adına göre; karta dokununca modül açılır', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 3000));
    final home = DashboardHome.fromJson(_json);
    final opened = <String>[];
    await t.pumpWidget(_wrap(ClubHomeBento(products: home.products, order: home.order, onOpen: opened.add)));
    await t.pumpAndSettle();

    Finder sem(String l) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == l);
    // Okuma sırası: önce üstteki, aynı hizadaysa soldaki (solda büyük kart, sağda yığın)
    bool before(String a, String b) {
      final pa = t.getTopLeft(sem(a)), pb = t.getTopLeft(sem(b));
      return pa.dy < pb.dy - 1 || ((pa.dy - pb.dy).abs() <= 1 && pa.dx < pb.dx);
    }
    // Benim sıram: ARCONNECT, TO-DO, PEOPLE, MAG, IDEA (AI'ın hemen üstünde), AI, ACADEMY
    expect(before('ARCONNECT', 'ARCON TO-DO'), isTrue);
    expect(before('ARCON TO-DO', 'ARCON PEOPLE'), isTrue);
    expect(before('ARCON PEOPLE', 'ARCON MAG'), isTrue);
    expect(before('ARCON MAG', 'ARCON IDEA'), isTrue);
    expect(before('ARCON IDEA', 'ARCON AI'), isTrue);
    expect(before('ARCON AI', 'ARCON ACADEMY'), isTrue);
    expect(find.textContaining('senin sıranla'), findsOneWidget);

    await t.tap(find.text('A–Z'));
    await t.pumpAndSettle();
    // A–Z: ACADEMY, AI, ARCONNECT, IDEA, MAG, PEOPLE, TO-DO
    expect(before('ARCON ACADEMY', 'ARCON AI'), isTrue);
    expect(before('ARCON AI', 'ARCONNECT'), isTrue);
    expect(find.textContaining('A–Z'), findsWidgets);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('arcon-home-bento-sort'), 'az'); // seçim hatırlanır

    await t.tap(sem('ARCON MAG'));
    expect(opened, ['mag']);
    expect(find.text('3'), findsOneWidget); // okunmamış rozeti
  });

  testWidgets('kart boyutu ürüne bağlı: CONNECT/TO-DO/AI büyük, MAG/IDEA yatay ve üst üste; fotoğraf yalnız büyüklerde', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 3000));
    final withPhotos = {
      ..._json,
      'products': [
        for (final p in _json['products']! as List) {...p as Map<String, Object?>, 'photo_url': 'https://example.com/${p['key']}.webp'},
      ],
    };
    final home = DashboardHome.fromJson(withPhotos);
    await t.pumpWidget(_wrap(ClubHomeBento(products: home.products, order: home.order, onOpen: (_) {})));
    await t.pump();

    Size sz(String l) => t.getSize(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == l));
    for (final big in ['ARCONNECT', 'ARCON TO-DO', 'ARCON AI']) {
      expect(sz(big).height, greaterThan(150), reason: big);
    }
    expect(sz('ARCON PEOPLE').height, 124);
    // MAG ve IDEA yatay, üst üste; toplam yükseklik (arada 10 boşluk) PEOPLE kadar
    expect(sz('ARCON MAG').width, greaterThan(sz('ARCON MAG').height));
    expect(sz('ARCON MAG').height + 10 + sz('ARCON IDEA').height, sz('ARCON PEOPLE').height);
    expect(t.getTopLeft(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'ARCON IDEA')).dy,
        greaterThan(t.getTopLeft(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'ARCON MAG')).dy));
    expect(find.byType(CachedNetworkImage), findsNWidgets(3));
  });

  testWidgets('ızgara kartları dar ekranda ve büyük yazıda taşmaz; özet ve düğme metni görünür', (t) async {
    final home = DashboardHome.fromJson(_json);
    for (final w in [320.0, 400.0]) {
      for (final scale in [1.0, 1.3]) {
        await t.binding.setSurfaceSize(Size(w, 3000));
        await t.pumpWidget(MediaQuery(
          data: MediaQueryData(size: Size(w, 3000), textScaler: TextScaler.linear(scale)),
          child: _wrap(ClubHomeBento(products: home.products, order: home.order, onOpen: (_) {})),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'genişlik $w, yazı $scale');
      }
    }
    expect(find.text('ARCONNECT aç'), findsOneWidget); // büyük kartta düğme metni
    expect(find.textContaining('kalın', findRichText: true), findsWidgets); // <b> ayrıştırıldı
    expect(find.textContaining('<b>', findRichText: true), findsNothing);
  });

  testWidgets('slider: ilk ürün görünür, kaydırarak geçilir, düğme ürünü açar', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 1200));
    final home = DashboardHome.fromJson(_json);
    final opened = <String>[];
    await t.pumpWidget(_wrap(ClubHomeSlider(products: home.products, onOpen: opened.add)));
    await t.pump();

    expect(find.text('ARCON AI aç'), findsOneWidget);
    await t.tap(find.text('ARCON AI aç'));
    expect(opened, ['ai_hub']);

    // Kaydırarak iki ürün ileri: AI → ARCONNECT → PEOPLE
    for (var k = 0; k < 2; k++) {
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1500);
      for (var j = 0; j < 8; j++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    for (var k = 0; k < 8; k++) {
      await t.pump(const Duration(milliseconds: 100)); // sayfa geçiş animasyonu (ilerleme çizgisi sürekli canlı)
    }
    expect(find.text('ARCON PEOPLE aç'), findsOneWidget);

    await t.tap(find.text('Eğitimini izle'));
    await t.pump(const Duration(milliseconds: 500)); // dokunma bitince ilerleme yeniden başlar (ilk kare başlangıcı kaydeder)
    expect(opened.last, 'akademi');

    // Otomatik geçiş: 6,5 sn sonra sıradaki ürün
    await t.pump(const Duration(milliseconds: 3000));
    await t.pump(const Duration(milliseconds: 3600));
    for (var k = 0; k < 8; k++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ARCON TO-DO aç'), findsOneWidget);

    await t.pumpWidget(const SizedBox()); // zamanlayıcılar kapanır
  });
}
