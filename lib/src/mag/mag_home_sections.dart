import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../ui/mono.dart';
import '../ui/skeleton.dart';
import 'mag_models.dart';
import '../i18n/i18n.dart';

/// Webdeki ArconMag ana sayfasının yeni bölümleri (arcon-mag.php, Kasım 2026):
/// tanıtım slider'ı, markalardan haberler, İçeriden, zaman makinesi, Bu Ayın Sorusu.
/// Ayrıca Marka Haberleri, tek marka haberi ve İçeriden ekranları.

Color _hex(String hex, Color fallback) {
  final h = hex.replaceAll('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? fallback : Color(v);
}

/// Bölüm başlığı: büyük harf + ince çizgi + isteğe bağlı "Tümünü gör".
class MagSectionHead extends StatelessWidget {
  const MagSectionHead(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 12, 10),
      child: Row(
        children: [
          Text(trUpper(title), style: c.text(11.5, weight: FontWeight.w800, spacing: 1.2)),
          const SizedBox(width: 10),
          Expanded(child: Divider(height: 1, thickness: 1, color: c.line)),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: c.ink, visualDensity: VisualDensity.compact),
              child: Text('$action →', style: c.text(12.5, weight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

/* ---------------------------------------------------------------- slider */

/// Üstteki tanıtım slider'ı (eski kapak/Gündem alanının yerine). 6 sn'de bir kendiliğinden döner.
class MagSlider extends StatefulWidget {
  const MagSlider({super.key, required this.slides, required this.onTap});
  final List<MagSlide> slides;
  final void Function(MagSlide) onTap;

  @override
  State<MagSlider> createState() => _MagSliderState();
}

class _MagSliderState extends State<MagSlider> {
  final _pc = PageController(viewportFraction: 0.92);
  int _i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pc.hasClients || widget.slides.length < 2) return;
      final next = (_i + 1) % widget.slides.length;
      _pc.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    if (widget.slides.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        const SizedBox(height: 14),
        SizedBox(
          height: 330,
          child: PageView.builder(
            controller: _pc,
            itemCount: widget.slides.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (context, i) {
              final s = widget.slides[i];
              final bg = c.dark ? c.field : _hex(s.bg, c.field);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: GestureDetector(
                  onTap: () => widget.onTap(s),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: ColoredBox(
                      color: bg,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 150,
                            width: double.infinity,
                            child: s.imageUrl.isEmpty
                                ? const SizedBox.shrink()
                                : CachedNetworkImage(
                                    imageUrl: s.imageUrl,
                                    memCacheWidth: 900,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                                  ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(trUpper(s.kicker), style: c.text(10.5, weight: FontWeight.w800, color: c.muted, spacing: 1.4)),
                                  const SizedBox(height: 6),
                                  Text(
                                    s.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: c.text(19, weight: FontWeight.w800, height: 1.2, spacing: -0.3),
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                    child: Text(
                                      s.text,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: c.text(13, color: c.muted, height: 1.4),
                                    ),
                                  ),
                                  if (s.cta.isNotEmpty)
                                    Text('${s.cta} →', style: c.text(13, weight: FontWeight.w800)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var k = 0; k < widget.slides.length; k++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: k == _i ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(color: k == _i ? c.ink : c.line, borderRadius: BorderRadius.circular(999)),
              ),
          ],
        ),
      ],
    );
  }
}

/* ---------------------------------------------------------------- marka haberleri */

class _BrandNewsImage extends StatelessWidget {
  const _BrandNewsImage({required this.item, this.radius = 12});
  final MagBrandNews item;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    Widget logo() => Container(
      color: const Color(0xFF111111),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(14),
      child: item.logoUrl.isNotEmpty
          ? CachedNetworkImage(imageUrl: item.logoUrl, fit: BoxFit.contain, errorWidget: (_, _, _) => const SizedBox.shrink())
          : Text(
              trUpper(item.brand),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: c.text(13, weight: FontWeight.w800, color: Colors.white, spacing: 1.2),
            ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: item.imageUrl.isEmpty
          ? logo()
          : CachedNetworkImage(imageUrl: item.imageUrl, memCacheWidth: 700, fit: BoxFit.cover, errorWidget: (_, _, _) => logo()),
    );
  }
}

/// "Markalardan haberler" yatay şeridi.
class MagBrandNewsStrip extends StatelessWidget {
  const MagBrandNewsStrip({super.key, required this.items, required this.onOpen, required this.onAll});
  final List<MagBrandNews> items;
  final void Function(MagBrandNews) onOpen;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MagSectionHead(tx('Markalardan haberler'), action: tx('Tümünü gör'), onAction: onAll),
        SizedBox(
          height: 236,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final n = items[i];
              return GestureDetector(
                onTap: () => onOpen(n),
                child: SizedBox(
                  width: 220,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: 128, width: 220, child: _BrandNewsImage(item: n)),
                      const SizedBox(height: 8),
                      Text(trUpper(n.brand), style: c.text(10, weight: FontWeight.w800, color: c.muted, spacing: 1.2)),
                      const SizedBox(height: 3),
                      Text(n.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: c.text(13.5, weight: FontWeight.w700, height: 1.3)),
                      const Spacer(),
                      Text(n.ago, style: c.text(11, color: c.faint)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Marka Haberleri: marka filtresi + liste (webdeki arcon-mag.php?view=marka-haberleri).
class MagBrandNewsScreen extends StatefulWidget {
  const MagBrandNewsScreen({super.key, required this.session, this.brand});
  final SessionController session;
  final String? brand;

  @override
  State<MagBrandNewsScreen> createState() => _MagBrandNewsScreenState();
}

class _MagBrandNewsScreenState extends State<MagBrandNewsScreen> {
  String? _brand;
  List<({String name, int count})> _brands = const [];
  List<MagBrandNews>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _brand = widget.brand;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _error = null);
    try {
      final j = await widget.session.api.magBrandNews(brand: _brand, force: force);
      if (!mounted) return;
      setState(() {
        _brands = ((j['brands'] as List?) ?? const [])
            .cast<Map>()
            .map((m) => (name: '${m['name'] ?? ''}', count: (m['count'] as num?)?.toInt() ?? 0))
            .toList();
        _items = magBrandNewsFromJson(j['items']);
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _pick(String? b) {
    if (b == _brand) return;
    setState(() {
      _brand = b;
      _items = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final items = _items;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(tx('Marka Haberleri'), style: c.text(18, weight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          if (_brands.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                children: [
                  _chip(c, tx('Tümü'), null, _brand == null),
                  for (final b in _brands) _chip(c, '${b.name}  ${b.count}', b.name, _brand == b.name),
                ],
              ),
            ),
          Expanded(
            child: items == null
                ? (_error == null
                      ? const SkeletonList(count: 6, leading: false, thumbnail: true)
                      : Center(child: Text(_error!, style: c.text(14, color: c.muted))))
                : RefreshIndicator(
                    color: c.ink,
                    onRefresh: () => _load(force: true),
                    child: items.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 120),
                              Text(
                                tx('Henüz haber toplanmadı. Birkaç dakika sonra tekrar bak.'),
                                textAlign: TextAlign.center,
                                style: c.text(14, color: c.muted),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                            itemCount: items.length,
                            separatorBuilder: (_, _) => Divider(height: 1, thickness: 1, color: c.line),
                            itemBuilder: (context, i) => _BrandNewsRow(
                              item: items[i],
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MagBrandItemScreen(session: widget.session, item: items[i]),
                                ),
                              ),
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(ArconMono c, String label, String? value, bool sel) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: GestureDetector(
      onTap: () => _pick(value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: sel ? c.ink : c.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? c.ink : c.line),
        ),
        child: Text(label, style: c.text(12, weight: FontWeight.w700, color: sel ? c.bg : c.ink)),
      ),
    ),
  );
}

class _BrandNewsRow extends StatelessWidget {
  const _BrandNewsRow({required this.item, required this.onTap});
  final MagBrandNews item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trUpper(item.brand), style: c.text(10, weight: FontWeight.w800, color: c.muted, spacing: 1.2)),
                  const SizedBox(height: 4),
                  Text(item.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: c.text(15, weight: FontWeight.w700, height: 1.3)),
                  const SizedBox(height: 6),
                  Text('${item.source} · ${item.ago}', style: c.text(12, color: c.faint)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            SizedBox(width: 96, height: 76, child: _BrandNewsImage(item: item)),
          ],
        ),
      ),
    );
  }
}

/// Tek marka haberi: görsel, başlık, kaynaktaki kısa özet; tamamı kaynak sitede (telifli içerik kopyalanmaz).
class MagBrandItemScreen extends StatefulWidget {
  const MagBrandItemScreen({super.key, required this.session, required this.item});
  final SessionController session;
  final MagBrandNews item;

  @override
  State<MagBrandItemScreen> createState() => _MagBrandItemScreenState();
}

class _MagBrandItemScreenState extends State<MagBrandItemScreen> {
  late MagBrandNews _item = widget.item;
  List<MagBrandNews> _more = const [];

  @override
  void initState() {
    super.initState();
    widget.session.api.magBrandItem(widget.item.id).then((j) {
      if (!mounted) return;
      setState(() {
        if (j['item'] is Map) _item = MagBrandNews.fromJson((j['item'] as Map).cast<String, dynamic>());
        _more = magBrandNewsFromJson(j['more']);
      });
    }).catchError((Object _) {});
  }

  Future<void> _openSource() async {
    final u = Uri.tryParse(_item.url);
    if (u == null) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final n = _item;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(n.brand, style: c.text(17, weight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text(trUpper(n.brand), style: c.text(11, weight: FontWeight.w800, color: c.muted, spacing: 1.3)),
          const SizedBox(height: 8),
          Text(n.title, style: c.text(22, weight: FontWeight.w800, height: 1.25, spacing: -0.3)),
          if (n.translated && n.titleOrig.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(tx('Otomatik çeviri · Orijinal başlık: {0}', [n.titleOrig]), style: c.text(12, color: c.faint, height: 1.35)),
          ],
          const SizedBox(height: 8),
          Text('${n.source}${n.ago.isNotEmpty ? ' · ${n.ago}' : ''}', style: c.text(12.5, color: c.muted)),
          const SizedBox(height: 16),
          AspectRatio(aspectRatio: 16 / 10, child: _BrandNewsImage(item: n, radius: 14)),
          if (n.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(n.summary, style: c.text(15.5, height: 1.55)),
          ],
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tx('Bu, haberin kaynağında paylaşılan kısa özetidir. Haberin tamamı {0} sitesinde.', [n.source]),
                  style: c.text(13, color: c.muted, height: 1.4),
                ),
                const SizedBox(height: 12),
                c.primaryButton(tx('Haberin tamamını oku'), busy: false, onPressed: _openSource),
              ],
            ),
          ),
          if (_more.isNotEmpty) ...[
            MagSectionHead(tx('Diğer {0} haberleri', [n.brand])),
            for (final m in _more)
              _BrandNewsRow(
                item: m,
                onTap: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(builder: (_) => MagBrandItemScreen(session: widget.session, item: m)),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/* ---------------------------------------------------------------- İçeriden */

class _LoopCard extends StatelessWidget {
  const _LoopCard({required this.item, this.width});
  final MagLoopItem item;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: c.ink,
                child: Text(item.initials, style: c.text(10, weight: FontWeight.w800, color: c.bg)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(item.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(13, weight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1,
              child: CachedNetworkImage(
                imageUrl: item.imageUrl,
                memCacheWidth: 700,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => ColoredBox(color: c.field),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(item.body, maxLines: width == null ? null : 3, overflow: width == null ? null : TextOverflow.ellipsis, style: c.text(13, height: 1.4)),
        ],
      ),
    );
  }
}

/// "İçeriden" yatay şeridi.
class MagLoopStrip extends StatelessWidget {
  const MagLoopStrip({super.key, required this.items, required this.onAll});
  final List<MagLoopItem> items;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MagSectionHead(tx('İçeriden'), action: tx('Tümünü gör'), onAction: onAll),
        SizedBox(
          height: 300,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) => _LoopCard(item: items[i], width: 190),
          ),
        ),
      ],
    );
  }
}

/// "İçeriden" — tüm paylaşımlar.
class MagLoopScreen extends StatefulWidget {
  const MagLoopScreen({super.key, required this.session});
  final SessionController session;

  @override
  State<MagLoopScreen> createState() => _MagLoopScreenState();
}

class _MagLoopScreenState extends State<MagLoopScreen> {
  List<MagLoopItem>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    try {
      final r = await widget.session.api.magLoop(force: force);
      if (mounted) setState(() => _items = r);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final items = _items;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(tx('İçeriden'), style: c.text(18, weight: FontWeight.w800)),
      ),
      body: items == null
          ? (_error == null
                ? const SkeletonList(count: 4, leading: false, thumbnail: true)
                : Center(child: Text(_error!, style: c.text(14, color: c.muted))))
          : RefreshIndicator(
              color: c.ink,
              onRefresh: () => _load(force: true),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 26),
                itemBuilder: (context, i) => _LoopCard(item: items[i]),
              ),
            ),
    );
  }
}

/* ---------------------------------------------------------------- zaman makinesi */

/// "Arşivden bugüne": bir yıl önce bugün + birkaç sayı önceki kapak.
class MagTimeMachineSection extends StatelessWidget {
  const MagTimeMachineSection({super.key, required this.tm, required this.onOpen, required this.onIssue});
  final MagTimeMachine tm;
  final void Function(MagPostSummary) onOpen;
  final void Function(String week) onIssue;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    if (tm.isEmpty) return const SizedBox.shrink();
    Widget card(MagPostSummary p, String badge, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 104,
              height: 104,
              child: p.coverUrl.isEmpty
                  ? ColoredBox(
                      color: c.line,
                      child: Center(child: Text(tx('Arşiv'), style: c.text(12, color: c.muted))),
                    )
                  : CachedNetworkImage(imageUrl: p.coverUrl, memCacheWidth: 400, fit: BoxFit.cover),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trUpper(badge), style: c.text(10, weight: FontWeight.w800, color: c.muted, spacing: 1.1)),
                    const SizedBox(height: 6),
                    Text(p.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: c.text(14, weight: FontWeight.w700, height: 1.3)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MagSectionHead(tx('Zaman makinesi')),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(tx('Arşivden bugüne: bir yıl önce bugün ve birkaç sayı önceki kapak.'), style: c.text(13, color: c.muted)),
        ),
        if (tm.issuePost != null)
          card(tm.issuePost!, tx('{0} sayı önce · Kapak', [tm.issueAgo]), () => onIssue(tm.issueWeek)),
        for (final p in tm.onThisDay.take(3)) card(p, tx('Bir yıl önce bugün'), () => onOpen(p)),
      ],
    );
  }
}

/* ---------------------------------------------------------------- Bu Ayın Sorusu */

class MagPollCard extends StatefulWidget {
  const MagPollCard({super.key, required this.session, required this.polls, required this.onChanged});
  final SessionController session;
  final List<MagPoll> polls;
  final void Function(MagPoll) onChanged;

  @override
  State<MagPollCard> createState() => _MagPollCardState();
}

class _MagPollCardState extends State<MagPollCard> {
  int? _busy;

  Future<void> _vote(MagPoll p, MagPollOption o) async {
    if (p.voted || _busy != null) return;
    setState(() => _busy = o.id);
    try {
      final r = await widget.session.api.magVote(p.id, o.id);
      if (r != null) widget.onChanged(r);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final polls = widget.polls;
    if (polls.isEmpty) return const SizedBox.shrink();
    final multi = polls.length > 1;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trUpper(multi ? tx('Bu Ayın Soruları') : tx('Bu Ayın Sorusu')), style: c.text(11, weight: FontWeight.w800, color: c.muted, spacing: 1.3)),
          for (var qi = 0; qi < polls.length; qi++) ...[
            const SizedBox(height: 12),
            if (multi) Text(tx('Soru {0}', [qi + 1]), style: c.text(11.5, weight: FontWeight.w700, color: c.faint)),
            Text(polls[qi].question, style: c.text(17, weight: FontWeight.w800, height: 1.3)),
            const SizedBox(height: 10),
            for (final o in polls[qi].options) _option(c, polls[qi], o),
            const SizedBox(height: 4),
            Text(
              polls[qi].voted ? tx('{0} oy · Oyunu verdin', [polls[qi].total]) : '${polls[qi].total} oy',
              style: c.text(12, color: c.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _option(ArconMono c, MagPoll p, MagPollOption o) {
    final mine = o.id == p.myOption;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: p.voted ? null : () => _vote(p, o),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: mine ? c.ink : c.line, width: mine ? 1.5 : 1),
            ),
            child: Stack(
              children: [
                if (p.voted)
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: (o.pct.clamp(0, 100)) / 100,
                      child: ColoredBox(color: c.line),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(child: Text(o.label, style: c.text(14, weight: mine ? FontWeight.w800 : FontWeight.w600))),
                      if (_busy == o.id)
                        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink))
                      else if (p.voted)
                        Text('${o.pct}%', style: c.text(13, weight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
