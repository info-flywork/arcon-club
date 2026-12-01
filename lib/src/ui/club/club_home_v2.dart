import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/models.dart';
import '../../i18n/i18n.dart';
import '../mono.dart';
import 'club_common.dart';

/// Yeni ana sayfa (webdeki dashboard'un yeni hâli; önizleme kullanıcıları):
/// üstte kendi kendine kayan ürün slider'ı, altında "Tüm modüller. Sana göre sıralı." ızgarası.
/// Veri `/api/v1/dashboard` → `home` (webdeki dashboard_products_lib.php ile aynı kaynak).

/// Koyu temada ürünün açık zemin rengi yerine koyu bir tonu.
Color _surface(ArconMono c, HomeProduct p) =>
    c.dark ? Color.lerp(p.accent, const Color(0xFF161A20), 0.86)! : p.bg;
Color _accentFg(ArconMono c, HomeProduct p) =>
    c.dark ? Color.lerp(p.accent, Colors.white, 0.45)! : p.accent;

/// "ARCON" + ürün adı (ürün renginde). ARCONNECT bitişik yazılır.
Widget _productTitle(ArconMono c, HomeProduct p, double size) {
  final base = c.text(
    size,
    weight: FontWeight.w800,
    height: 1.0,
    spacing: -size * 0.035,
    color: c.ink,
  );
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: 'ARCON', style: base),
        TextSpan(
          text: p.short == 'NECT' ? 'NECT' : ' ${p.short}',
          style: base.copyWith(color: _accentFg(c, p)),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

/// Fotoğraf yoksa ya da yüklenemezse: beyaz kart üzerinde ürün ikonu.
class _IconTile extends StatelessWidget {
  const _IconTile({required this.product, required this.size, this.badge = 0});
  final HomeProduct product;
  final double size;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.dark ? const Color(0xFF1F242C) : Colors.white,
            borderRadius: BorderRadius.circular(size * 0.26),
          ),
          child: Icon(
            clubFeatureIcon(product.moduleKey),
            size: size * 0.46,
            color: _accentFg(c, product),
          ),
        ),
        if (badge > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              constraints: const BoxConstraints(minWidth: 22),
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFE5112B),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _surface(c, product), width: 2.5),
              ),
              child: Text(
                badge > 99 ? '99+' : '$badge',
                style: c.text(
                  10.5,
                  weight: FontWeight.w800,
                  color: Colors.white,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.product, required this.aspect, this.radius = 18});
  final HomeProduct product;
  final double aspect;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final placeholder = ColoredBox(
      color: Color.lerp(
        _surface(c, product),
        c.dark ? Colors.black : Colors.white,
        0.35,
      )!,
    );
    return AspectRatio(
      aspectRatio: aspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: product.photoUrl == null
            ? placeholder
            : CachedNetworkImage(
                imageUrl: product.photoUrl!,
                fit: BoxFit.cover,
                // Yüzler fotoğrafların üst kısmında: kırpma üstten yapılmasın
                alignment: const Alignment(0, -0.45),
                memCacheWidth: 1100,
                fadeInDuration: const Duration(milliseconds: 220),
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ürün slider'ı
// ---------------------------------------------------------------------------

class ClubHomeSlider extends StatefulWidget {
  const ClubHomeSlider({
    super.key,
    required this.products,
    required this.onOpen,
  });

  final List<HomeProduct> products;
  final void Function(String moduleKey) onOpen;

  @override
  State<ClubHomeSlider> createState() => _ClubHomeSliderState();
}

class _ClubHomeSliderState extends State<ClubHomeSlider>
    with SingleTickerProviderStateMixin {
  static const _delay = Duration(milliseconds: 6500);
  final _page = PageController();
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: _delay)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _go(_index + 1);
        });
  int _index = 0;
  bool _reduce = false;

  bool get _hasAcademy => widget.products.any((p) => p.key == 'akademi');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      _progress.value = 1;
    } else if (!_progress.isAnimating && widget.products.length > 1) {
      _progress.forward(from: _progress.value);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _page.dispose();
    super.dispose();
  }

  void _go(int i) {
    final n = widget.products.length;
    if (n < 2 || !_page.hasClients) return;
    final next = (i + n) % n;
    _page.animateToPage(
      next,
      duration: Duration(milliseconds: _reduce ? 1 : 520),
      curve: Curves.easeInOutCubic,
    );
  }

  void _onPage(int i) {
    setState(() => _index = i);
    if (_reduce) return;
    _progress.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final products = widget.products;
    if (products.isEmpty) return const SizedBox.shrink();
    final current = products[_index.clamp(0, products.length - 1)];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 700;
        final pad = wide ? 32.0 : 20.0;
        final photoW = wide
            ? (box.maxWidth - pad * 2) * 0.48
            : box.maxWidth - pad * 2;
        final photoH = photoW / 1.6;
        // Yükseklik: fotoğraf + başlık + açıklama + öne çıkanlar + düğmeler (telefon) / fotoğrafla yan yana (tablet)
        final textH =
            256.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
        final bottomPad = 12.0;
        final pageH = wide
            ? (photoH > textH ? photoH : textH) + pad * 2
            : photoH + textH + pad + bottomPad;
        return AnimatedContainer(
          duration: Duration(milliseconds: _reduce ? 0 : 600),
          curve: Curves.easeOut,
          color: _surface(c, current),
          child: Column(
            children: [
              SizedBox(
                height: pageH,
                child: Listener(
                  // basılı tutarken / kaydırırken otomatik geçiş beklesin
                  onPointerDown: (_) => _progress.stop(),
                  onPointerUp: (_) {
                    if (!_reduce && products.length > 1) _progress.forward();
                  },
                  onPointerCancel: (_) {
                    if (!_reduce && products.length > 1) _progress.forward();
                  },
                  child: PageView.builder(
                    controller: _page,
                    itemCount: products.length,
                    onPageChanged: _onPage,
                    itemBuilder: (context, i) =>
                        _slide(c, products[i], pad, wide, photoW),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _slide(
    ArconMono c,
    HomeProduct p,
    double pad,
    bool wide,
    double photoW,
  ) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _productTitle(c, p, wide ? 44 : 34),
        const SizedBox(height: 10),
        Text(
          p.description,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: c.text(15, color: c.muted, height: 1.45),
        ),
        const SizedBox(height: 12),
        for (final pt in p.points.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 13,
                    color: _accentFg(c, p),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    pt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.text(13.5, weight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Flexible(
              child: FilledButton(
                onPressed: () => widget.onOpen(p.moduleKey),
                style: FilledButton.styleFrom(
                  backgroundColor: c.ink,
                  foregroundColor: c.bg,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  shape: const StadiumBorder(),
                  textStyle: c.text(14.5, weight: FontWeight.w700),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        p.cta.isNotEmpty ? p.cta : tx('Aç'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.arrow_forward_rounded, size: 18),
                  ],
                ),
              ),
            ),
            if (_hasAcademy && p.key != 'akademi') ...[
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: () => widget.onOpen('akademi'),
                style: TextButton.styleFrom(
                  foregroundColor: c.ink,
                  textStyle: c.text(13.5, weight: FontWeight.w600),
                ),
                icon: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 18,
                  color: _accentFg(c, p),
                ),
                label: Text(tx('Eğitimini izle')),
              ),
            ],
          ],
        ),
      ],
    );
    final photo = p.photoUrl != null
        ? _Photo(product: p, aspect: 1.6, radius: 20)
        : AspectRatio(
            aspectRatio: 1.6,
            child: Center(child: _IconTile(product: p, size: 120)),
          );
    return Semantics(
      container: true,
      button: true,
      label: p.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onOpen(p.moduleKey),
        child: SizedBox.expand(
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 16),
            child: wide
                ? Row(
                    children: [
                      Expanded(child: text),
                      const SizedBox(width: 28),
                      SizedBox(width: photoW, child: photo),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [photo, const SizedBox(height: 14), text],
                  ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Tüm modüller. Sana göre sıralı." ızgarası
// ---------------------------------------------------------------------------

/// Izgara kart boyutları. Boyut ürüne bağlı, sıraya değil:
/// en büyükler ARCONNECT, TO-DO, AI (fotoğraf yalnız bunlarda); küçükler MAG, IDEA; gerisi orta.
/// [hero] yan yana iki büyük kart, [heroWide] tek kalan büyük kart (tam genişlik).
enum _Size { hero, heroWide, mid, small }

const _bigKeys = {'talk', 'todo', 'ai'};
const _smallKeys = {'mag', 'idea'};

_Size _sizeOf(HomeProduct p) => _bigKeys.contains(p.key)
    ? _Size.hero
    : _smallKeys.contains(p.key)
    ? _Size.small
    : _Size.mid;

class ClubHomeBento extends StatefulWidget {
  const ClubHomeBento({
    super.key,
    required this.products,
    required this.order,
    required this.onOpen,
  });

  final List<HomeProduct> products;
  final List<String> order;
  final void Function(String moduleKey) onOpen;

  @override
  State<ClubHomeBento> createState() => _ClubHomeBentoState();
}

class _ClubHomeBentoState extends State<ClubHomeBento> {
  static const _prefKey = 'arcon-home-bento-sort';
  static const _gap = 10.0;
  bool _az = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance()
        .then((p) {
          if (mounted && p.getString(_prefKey) == 'az') {
            setState(() => _az = true);
          }
        })
        .catchError((_) {});
  }

  void _setSort(bool az) {
    if (az == _az) return;
    setState(() => _az = az);
    SharedPreferences.getInstance()
        .then((p) => p.setString(_prefKey, az ? 'az' : 'mine'))
        .catchError((_) => true);
  }

  List<HomeProduct> get _sorted {
    final list = [...widget.products];
    if (_az) {
      String k(HomeProduct p) =>
          p.name.replaceFirst(RegExp(r'^ARCON\s+'), '').toLowerCase();
      list.sort((a, b) => k(a).compareTo(k(b)));
    } else {
      final rank = {
        for (var i = 0; i < widget.order.length; i++) widget.order[i]: i,
      };
      list.sort((a, b) => (rank[a.key] ?? 99).compareTo(rank[b.key] ?? 99));
      // People / Mag / Idea — AI kartının hemen üstünde
      const bump = {'people', 'mag', 'idea'};
      final moved = list.where((p) => bump.contains(p.key)).toList();
      if (moved.isNotEmpty) {
        list.removeWhere((p) => bump.contains(p.key));
        final aiAt = list.indexWhere((p) => p.key == 'ai');
        if (aiAt >= 0) {
          list.insertAll(aiAt, moved);
        } else {
          list.addAll(moved);
        }
      }
    }
    return list;
  }

  /// Satırlara dizer; sıra korunur, gerekirse yakındaki (en fazla 3 sonraki)
  /// uygun boyutlu kart satıra çekilir:
  /// büyük+büyük · tam genişlik büyük · orta+küçük+küçük · orta+orta · orta+küçük.
  List<Widget> _gridRows(ArconMono c, List<HomeProduct> items) {
    final rest = [...items];
    HomeProduct? pull(_Size size) {
      for (var k = 0; k < rest.length && k < 3; k++) {
        if (_sizeOf(rest[k]) == size) return rest.removeAt(k);
      }
      return null;
    }

    Widget row(double h, List<(HomeProduct, _Size, int)> cells) => SizedBox(
      height: h,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var k = 0; k < cells.length; k++) ...[
            if (k > 0) const SizedBox(width: _gap),
            Expanded(
              flex: cells[k].$3,
              child: _card(c, cells[k].$1, cells[k].$2),
            ),
          ],
        ],
      ),
    );

    final rows = <Widget>[];
    while (rest.isNotEmpty) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: _gap));
      final p = rest.removeAt(0);
      switch (_sizeOf(p)) {
        case _Size.hero || _Size.heroWide:
          final q = pull(_Size.hero);
          rows.add(
            q != null
                ? row(256, [(p, _Size.hero, 1), (q, _Size.hero, 1)])
                : row(164, [(p, _Size.heroWide, 1)]),
          );
        case _Size.mid || _Size.small:
          // Küçükler (MAG, IDEA) yatay kart olarak üst üste; toplam yükseklik yanındaki orta kart kadar
          final first = p;
          final smalls = <HomeProduct>[
            if (_sizeOf(first) == _Size.small) first,
          ];
          while (smalls.length < 2) {
            final s = pull(_Size.small);
            if (s == null) break;
            smalls.add(s);
          }
          final mid = _sizeOf(first) == _Size.mid ? first : pull(_Size.mid);
          if (smalls.isEmpty) {
            final m2 = pull(_Size.mid);
            rows.add(
              row(124, [
                (first, _Size.mid, 1),
                if (m2 != null) (m2, _Size.mid, 1),
              ]),
            );
          } else if (mid == null && smalls.length == 1) {
            rows.add(row(124, [(smalls.first, _Size.mid, 1)]));
          } else {
            final stack = Column(
              children: [
                for (var k = 0; k < smalls.length; k++) ...[
                  if (k > 0) const SizedBox(height: _gap),
                  Expanded(child: _card(c, smalls[k], _Size.small)),
                ],
              ],
            );
            rows.add(
              SizedBox(
                height: 124,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (mid != null) ...[
                      Expanded(child: _card(c, mid, _Size.mid)),
                      const SizedBox(width: _gap),
                    ],
                    Expanded(child: stack),
                  ],
                ),
              ),
            );
          }
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final items = _sorted;
    final title = c.text(
      20,
      weight: FontWeight.w800,
      height: 1.1,
      spacing: -0.4,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${tx('Tüm modüller.')} ', style: title),
                TextSpan(
                  text: tx('Sana göre sıralı.'),
                  style: title.copyWith(color: c.faint),
                ),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                _az
                    ? tx('{0} uygulama, A–Z', [items.length])
                    : tx('{0} uygulama, senin sıranla', [items.length]),
                style: c.text(13, color: c.muted),
              ),
            ),
            _sortToggle(c),
          ],
        ),
        const SizedBox(height: 14),
        ..._gridRows(c, items),
      ],
    );
  }

  Widget _sortToggle(ArconMono c) {
    Widget opt(String label, bool az) {
      final on = _az == az;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _setSort(az),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: on
                  ? (c.dark ? const Color(0xFF2C323B) : Colors.white)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: on && !c.dark
                  ? const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: c.text(
                12.5,
                weight: FontWeight.w600,
                color: on ? c.ink : c.muted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF1F242C) : const Color(0xFFEBEBEE),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [opt(tx('Benim sıram'), false), opt('A–Z', true)],
      ),
    );
  }

  /// Kartın ortasındaki metin bölümü: büyük yazı boyutunda taşma hatası vermek yerine kırpılır.
  Widget _flex(Widget child) => Expanded(
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: child,
    ),
  );

  /// Bento metni: `<b>…</b>` kısımları koyu ve kalın.
  Widget _summary(ArconMono c, HomeProduct p, double size, int lines) {
    final base = c.text(size, color: c.muted, height: 1.35);
    final bold = base.copyWith(color: c.ink, fontWeight: FontWeight.w700);
    final spans = <TextSpan>[];
    final re = RegExp(r'<b>(.*?)</b>');
    var last = 0;
    for (final m in re.allMatches(p.summary)) {
      if (m.start > last) {
        spans.add(TextSpan(text: p.summary.substring(last, m.start)));
      }
      spans.add(TextSpan(text: m.group(1), style: bold));
      last = m.end;
    }
    if (last < p.summary.length) {
      spans.add(TextSpan(text: p.summary.substring(last)));
    }
    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// "Sohbetlere git →" — ürün renginde, kartın altında.
  Widget _cta(ArconMono c, HomeProduct p, double size) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          p.cta.isNotEmpty ? p.cta : tx('Aç'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: c.text(size, weight: FontWeight.w700, color: _accentFg(c, p)),
        ),
      ),
      const SizedBox(width: 4),
      Icon(Icons.arrow_forward_rounded, size: size + 2, color: _accentFg(c, p)),
    ],
  );

  Widget _title(ArconMono c, HomeProduct p, double size) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: _productTitle(c, p, size),
  );

  Widget _card(ArconMono c, HomeProduct p, _Size size) {
    final Widget body;
    switch (size) {
      case _Size.hero:
        final hasPhoto = p.photoUrl != null;
        body = Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasPhoto)
                SizedBox(
                  height: 92,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: _Photo(product: p, aspect: 2, radius: 12),
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _IconTile(product: p, size: 36, badge: p.badge),
                      ),
                    ],
                  ),
                ),
              if (hasPhoto) const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _title(c, p, 19)),
                  if (!hasPhoto) ...[
                    const SizedBox(width: 8),
                    _IconTile(product: p, size: 40, badge: p.badge),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              _flex(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _summary(c, p, 12.5, 3),
                    if (!hasPhoto) ...[
                      const SizedBox(height: 10),
                      for (final pt in p.points.take(3))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: _accentFg(c, p),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  pt,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: c.text(11.5, weight: FontWeight.w500),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              _cta(c, p, 12.5),
            ],
          ),
        );
      case _Size.heroWide:
        body = Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 0, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title(c, p, 20),
                      const SizedBox(height: 7),
                      _flex(_summary(c, p, 12.5, 3)),
                      const SizedBox(height: 6),
                      _cta(c, p, 12.5),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 132,
                child: p.photoUrl != null
                    ? Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: _Photo(product: p, aspect: 1, radius: 12),
                          ),
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: _IconTile(
                              product: p,
                              size: 36,
                              badge: p.badge,
                            ),
                          ),
                        ],
                      )
                    : Center(
                        child: _IconTile(product: p, size: 64, badge: p.badge),
                      ),
              ),
            ],
          ),
        );
      case _Size.mid:
        body = Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(c, p, 15.5),
              const SizedBox(height: 5),
              _flex(_summary(c, p, 11.5, 4)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _cta(c, p, 11.5),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _IconTile(product: p, size: 34, badge: p.badge),
                ],
              ),
            ],
          ),
        );
      case _Size.small:
        // Yatay kart: solda "ARCON MAG", sağda ikon
        body = Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            children: [
              Expanded(child: _title(c, p, 15.5)),
              const SizedBox(width: 8),
              _IconTile(product: p, size: 36, badge: p.badge),
            ],
          ),
        );
    }

    return Semantics(
      button: true,
      label: p.name,
      child: Material(
        color: _surface(c, p),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: () => widget.onOpen(p.moduleKey), child: body),
      ),
    );
  }
}
