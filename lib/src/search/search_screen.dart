import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../config.dart';
import '../ui/mono.dart';
import '../ui/native_fallback.dart';
import '../ui/skeleton.dart';
import '../i18n/i18n.dart';

/// Bilgi bankası kaydı (form, şablon, nasıl yapılır).
class KbEntry {
  KbEntry.fromJson(Map<String, dynamic> j)
    : id = j['id'] is num ? (j['id'] as num).toInt() : int.tryParse('${j['id']}') ?? 0,
      title = '${j['title'] ?? ''}',
      body = '${j['body'] ?? ''}',
      category = '${j['category'] ?? ''}',
      linkUrl = '${j['link_url'] ?? ''}',
      linkLabel = '${j['link_label'] ?? ''}',
      fileName = '${j['file_name'] ?? ''}',
      filePath = '${j['file_path'] ?? ''}';

  final int id;
  final String title;
  final String body;
  final String category;
  final String linkUrl;
  final String linkLabel;
  final String fileName;

  /// Token ile indirilen dosya yolu (api/v1/search?action=file&id=..).
  final String filePath;
}

class SearchHit {
  SearchHit.fromJson(Map<String, dynamic> j)
    : cat = '${j['cat'] ?? ''}',
      title = '${j['title'] ?? ''}',
      blurb = '${j['blurb'] ?? ''}',
      tags = ((j['tags'] as List?) ?? const []).map((e) => '$e').toList(),
      path = '${j['path'] ?? ''}',
      image = '${j['image'] ?? ''}',
      kb = j['kb'] is Map ? KbEntry.fromJson((j['kb'] as Map).cast<String, dynamic>()) : null;

  final String cat;
  final String title;
  final String blurb;
  final List<String> tags;

  /// Uygulama içi göreli yol (MAG / People yerli ekranla açılır). Bilgi bankasında boş.
  final String path;
  final String image;
  final KbEntry? kb;
}

/// AI özetinin bir turu (soru + cevap + kaynaklar).
class _Turn {
  _Turn(this.q, {this.imageName});
  final String q;
  final String? imageName;
  String answer = '';
  bool loading = true;
  String? error;
  List<KbEntry> kb = const [];
  List<({String title, String path})> site = const [];
  List<({String title, String url})> web = const [];
  List<String> related = const [];
}

/// ARCON SEARCH — webdeki arcon-search ile aynı motor ve yeni deneyim: "Arcon'da ara ya da sor".
/// Liste araması (bilgi bankası en üstte, alaka sırası) + AI özeti (kaynaklar, devam sorusu, ilgili sorular) + görselle sorma.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.session, required this.config, required this.onOpenPath});

  final SessionController session;
  final ArconAppConfig config;

  /// Sonuca dokununca (yerli ekran varsa o, yoksa WebView). Ana kabuk sağlar.
  final void Function(BuildContext context, String path, String title) onOpenPath;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _recentKey = 'arcon-search-recent';
  static List<String> get _examples => [tx('İzin formunu nasıl alırım?'), tx('Harcama formu'), tx('IT destek talebi'), tx('ArconMag'), tx('AI Akademi')];

  final _q = TextEditingController();
  final _focus = FocusNode();
  final _follow = TextEditingController();
  Timer? _debounce;
  String _cat = 'all';
  List<({String key, String label})> _cats = [
    (key: 'all', label: tx('Tümü')),
    (key: 'kb', label: tx('Bilgi Bankası')),
    (key: 'magazine', label: tx('ArconMag')),
    (key: 'people', label: tx('Kişiler')),
    (key: 'modules', label: tx('Modüller')),
    (key: 'events', label: tx('Etkinlik')),
    (key: 'locations', label: tx('Departman')),
    (key: 'topics', label: tx('Konular')),
  ];
  List<SearchHit>? _hits;
  bool _loading = false;
  String? _error;
  List<String> _recent = const [];
  int _seq = 0;

  /// AI özeti konuşması (ilk soru + devam soruları). Yeni arama başlayınca sıfırlanır.
  final List<_Turn> _turns = [];
  int _askSeq = 0;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _recent = p.getStringList(_recentKey) ?? const []);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _follow.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    if (v.trim().length < 2) {
      setState(() {
        _hits = null;
        _loading = false;
        _turns.clear();
      });
      return;
    }
    // Yazarken liste sonuçları (öneri gibi); AI özeti yalnızca aratınca
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(v.trim()));
  }

  /// Ara: liste + AI özeti (web'de Enter ile aynı).
  void _submit(String v) {
    final q = v.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    _run(q, remember: true);
    _ask(q, fresh: true);
  }

  Future<void> _run(String q, {bool remember = false}) async {
    if (q.isEmpty) return;
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    if (remember) _remember(q);
    try {
      final j = await widget.session.api.searchJson(q, cat: _cat);
      if (!mounted || seq != _seq) return; // eski arama sonucu gelirse at
      setState(() {
        _hits = [for (final r in ((j['results'] as List?) ?? const []).whereType<Map>()) SearchHit.fromJson(r.cast<String, dynamic>())];
        final cats = ((j['categories'] as List?) ?? const []).whereType<Map>().toList();
        if (cats.isNotEmpty) _cats = [for (final c in cats) (key: '${c['key']}', label: '${c['label']}')];
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted || seq != _seq) return;
      if (_hits == null && serverLacksApi(e)) {
        openWebFallback(
          context,
          session: widget.session,
          config: widget.config,
          title: tx('ARCON SEARCH'),
          path: 'arcon-search-demo?q=${Uri.encodeQueryComponent(q)}',
        );
        return;
      }
      setState(() => _error = e.message);
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  /// AI özeti iste. [fresh]: yeni konuşma (ilk soru); değilse devam sorusu (önceki soru-cevaplar gider).
  Future<void> _ask(String q, {bool fresh = false, String? imageDataUrl, String? imageName}) async {
    final seq = ++_askSeq;
    if (fresh) _turns.clear();
    final history = [
      for (final t in _turns)
        if (!t.loading && t.error == null) {'q': t.q, 'a': t.answer},
    ];
    final turn = _Turn(q, imageName: imageName);
    setState(() => _turns.add(turn));
    try {
      final r = await widget.session.api.searchAnswer(q, history: history, imageDataUrl: imageDataUrl);
      if (!mounted || seq != _askSeq && fresh) return;
      setState(() {
        turn.loading = false;
        turn.answer = '${r['answer'] ?? ''}';
        turn.kb = [for (final k in ((r['kb'] as List?) ?? const []).whereType<Map>()) KbEntry.fromJson(k.cast<String, dynamic>())];
        turn.site = [
          for (final x in ((r['site'] as List?) ?? const []).whereType<Map>()) (title: '${x['title'] ?? ''}', path: '${x['path'] ?? ''}'),
        ];
        turn.web = [
          for (final x in ((r['web'] as List?) ?? const []).whereType<Map>()) (title: '${x['title'] ?? ''}', url: '${x['url'] ?? ''}'),
        ];
        turn.related = ((r['related'] as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
      });
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted) return;
      setState(() {
        turn.loading = false;
        turn.error = e.message;
      });
    }
  }

  /// Görselle sor: kamera ya da galeriden; telefonda küçültülür (web gibi en fazla ~4 MB).
  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final c = ArconMono.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: c.ink),
                title: Text(tx('Fotoğraf çek'), style: c.text(15)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: Icon(Icons.photo_library_outlined, color: c.ink),
                title: Text(tx('Galeriden seç'), style: c.text(15)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (source == null) return;
    final x = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    final lower = x.name.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    final q = _q.text.trim();
    if (!mounted) return;
    _ask(q.isEmpty ? '' : q, fresh: true, imageDataUrl: 'data:$mime;base64,${base64Encode(bytes)}', imageName: x.name);
  }

  Future<void> _remember(String q) async {
    final next = [q, ..._recent.where((r) => r.toLowerCase() != q.toLowerCase())].take(8).toList();
    setState(() => _recent = next);
    try {
      (await SharedPreferences.getInstance()).setStringList(_recentKey, next);
    } catch (_) {}
  }

  Future<void> _clearRecent() async {
    setState(() => _recent = const []);
    try {
      (await SharedPreferences.getInstance()).remove(_recentKey);
    } catch (_) {}
  }

  void _pick(String q) {
    _q.text = q;
    _q.selection = TextSelection.collapsed(offset: q.length);
    _submit(q);
  }

  void _open(SearchHit h) {
    _remember(_q.text.trim());
    if (h.kb != null) {
      _openKb(h.kb!);
      return;
    }
    if (h.path.isNotEmpty) widget.onOpenPath(context, h.path, h.title);
  }

  void _openKb(KbEntry k) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KbEntryScreen(session: widget.session, entry: k)));

  static IconData _icon(String cat) => switch (cat) {
    'kb' => Icons.description_outlined,
    'magazine' => Icons.newspaper_outlined,
    'people' => Icons.person_outline_rounded,
    'modules' => Icons.widgets_outlined,
    'events' => Icons.event_outlined,
    'topics' => Icons.tag_rounded,
    'locations' => Icons.apartment_outlined,
    _ => Icons.search_rounded,
  };

  String _catLabel(String key) => _cats.where((c) => c.key == key).firstOrNull?.label ?? key;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final pad = MediaQuery.paddingOf(context);
    final q = _q.text.trim();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tx('Geri'),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.arrow_back_rounded, color: c.ink),
                    ),
                    Expanded(child: _searchBar(c, q)),
                  ],
                ),
              ),
              // Google gibi: süzgeç sekmeleri yalnız arama yapılınca (boş ekranda işe yaramıyor)
              if (_hits != null || _turns.isNotEmpty) _tabs(c, q),
              Expanded(child: _body(c, q, pad.bottom)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(ArconMono c, String q, double bottom) {
    final hits = _hits;
    if (hits == null && _turns.isEmpty) {
      if (_loading) return const SkeletonList(count: 7, leadingSize: 40);
      return _emptyState(c, bottom);
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottom),
      children: [
        if (_turns.isNotEmpty) ...[_answerCard(c), const SizedBox(height: 8)],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Center(child: Text(_error!, style: c.text(14, color: c.muted))),
          )
        else if (_loading && (hits == null || hits.isEmpty))
          const SizedBox(height: 300, child: SkeletonList(count: 5, leadingSize: 40))
        else if (hits != null && hits.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(Icons.search_off_rounded, size: 36, color: c.faint),
                const SizedBox(height: 8),
                Text(
                  _turns.isEmpty ? tx('"{0}" için sonuç yok. Aratırsan AI özetiyle cevaplamayı dener.', [q]) : tx('"{0}" için liste sonucu yok', [q]),
                  textAlign: TextAlign.center,
                  style: c.text(14, color: c.muted),
                ),
              ],
            ),
          )
        else if (hits != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 2),
            child: Text(tx('Yaklaşık {0} sonuç', [hits.length]), style: c.text(12.5, color: c.faint)),
          ),
          // Web gibi tek liste, alaka sırası (bilgi bankası en üstte); Google gibi ince ayraçlı
          for (var i = 0; i < hits.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
            _hitRow(c, hits[i]),
          ],
        ],
      ],
    );
  }

  /// Google arama çubuğu: hap biçimi, hafif gölge; solda büyüteç, sağda temizle + görselle ara (Lens gibi).
  Widget _searchBar(ArconMono c, String q) => Container(
    height: 50,
    decoration: BoxDecoration(
      color: c.dark ? c.field : c.bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: c.dark ? c.line : const Color(0x14000000)),
      boxShadow: c.dark ? null : const [BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 1))],
    ),
    child: Row(
      children: [
        const SizedBox(width: 16),
        Icon(Icons.search_rounded, size: 22, color: c.muted),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _q,
            focusNode: _focus,
            autofocus: true,
            onChanged: _onChanged,
            onSubmitted: _submit,
            textInputAction: TextInputAction.search,
            style: c.text(16, weight: FontWeight.w500),
            cursorColor: c.ink,
            keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: tx('Arcon’da ara ya da sor'),
              hintStyle: c.text(16, color: c.faint),
            ),
          ),
        ),
        if (q.isNotEmpty)
          IconButton(
            tooltip: tx('Temizle'),
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 20, color: c.muted),
            onPressed: () {
              _q.clear();
              setState(() {
                _hits = null;
                _turns.clear();
              });
              _focus.requestFocus();
            },
          ),
        if (q.isNotEmpty) Container(width: 1, height: 22, color: c.line),
        IconButton(
          tooltip: tx('Görselle sor'),
          onPressed: _pickImage,
          icon: Icon(Icons.center_focus_weak_rounded, size: 22, color: c.ink),
        ),
        const SizedBox(width: 4),
      ],
    ),
  );

  /// Google sekmeleri: düz yazı, seçilinin altında kalın çizgi.
  Widget _tabs(ArconMono c, String q) => Container(
    height: 44,
    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        for (final cat in _cats)
          InkWell(
            onTap: () {
              setState(() => _cat = cat.key);
              if (q.length >= 2) _run(q);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: _cat == cat.key ? c.ink : Colors.transparent, width: 3)),
              ),
              child: Text(
                cat.label,
                style: c.text(14, weight: _cat == cat.key ? FontWeight.w700 : FontWeight.w500, color: _cat == cat.key ? c.ink : c.muted),
              ),
            ),
          ),
      ],
    ),
  );

  /// Google öneri satırı: solda ikon, metin, sağda kutuya taşıma oku.
  Widget _suggestRow(ArconMono c, IconData icon, String text, {VoidCallback? onLongPress}) => InkWell(
    onTap: () => _pick(text),
    onLongPress: onLongPress,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 13, 8, 13),
      child: Row(
        children: [
          Icon(icon, size: 21, color: c.muted),
          const SizedBox(width: 18),
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(15.5))),
          IconButton(
            tooltip: tx('Kutuya al'),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              _q.text = '$text ';
              _q.selection = TextSelection.collapsed(offset: _q.text.length);
              _focus.requestFocus();
              _onChanged(_q.text);
            },
            icon: Icon(Icons.north_west_rounded, size: 18, color: c.faint),
          ),
        ],
      ),
    ),
  );

  Widget _emptyState(ArconMono c, double bottom) => ListView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: EdgeInsets.fromLTRB(0, 8, 0, 24 + bottom),
    children: [
      if (_recent.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
          child: Row(
            children: [
              Text(tx('Son aramalar'), style: c.text(13.5, weight: FontWeight.w700, color: c.muted)),
              const Spacer(),
              TextButton(
                onPressed: _clearRecent,
                style: TextButton.styleFrom(foregroundColor: c.muted),
                child: Text(tx('Tümünü sil'), style: c.text(13, weight: FontWeight.w600, color: c.muted)),
              ),
            ],
          ),
        ),
        for (final r in _recent) _suggestRow(c, Icons.history_rounded, r),
        const SizedBox(height: 8),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
        child: Text(tx('Sık sorulanlar'), style: c.text(13.5, weight: FontWeight.w700, color: c.muted)),
      ),
      for (final s in _examples) _suggestRow(c, Icons.trending_up_rounded, s),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 16, color: c.faint),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tx('Aratınca AI özeti, cevabı bilgi bankası ve ARCON sayfalarındaki kaynaklarıyla getirir.'),
                style: c.text(12.5, color: c.faint, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  /// Google sonuç kartı: kaynak satırı (yuvarlak ikon + kategori), büyük başlık, 2 satır özet; görsel sağda.
  Widget _hitRow(ArconMono c, SearchHit h) => InkWell(
    onTap: () => _open(h),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(color: c.field, shape: BoxShape.circle, border: Border.all(color: c.line)),
                      child: Icon(_icon(h.cat), size: 14, color: c.ink),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_catLabel(h.cat), style: c.text(12.5, weight: FontWeight.w600)),
                          Text(
                            h.kb != null ? (h.kb!.category.isNotEmpty ? h.kb!.category : tx('Bilgi Bankası')) : tx('arcon › {0}', [h.path.split('?').first]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: c.text(11.5, color: c.faint),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(17, weight: FontWeight.w600, height: 1.3)),
                if (h.blurb.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(h.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text(13.5, color: c.muted, height: 1.4)),
                ],
                if (h.kb?.fileName.isNotEmpty ?? false) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.attach_file_rounded, size: 15, color: c.muted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(h.kb!.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12.5, weight: FontWeight.w600, color: c.muted)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (h.image.isNotEmpty) ...[
            const SizedBox(width: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                imageUrl: h.image,
                width: 84,
                height: 84,
                memCacheWidth: 260,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  /// AI özeti: her tur için cevap + kaynak çipleri; sonda devam sorusu kutusu ve ilgili sorular.
  Widget _answerCard(ArconMono c) {
    final last = _turns.last;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: c.ink),
              const SizedBox(width: 6),
              Text(trUpper(tx('AI özeti')), style: c.text(11, weight: FontWeight.w800, spacing: 1.3)),
            ],
          ),
          for (var i = 0; i < _turns.length; i++) ...[
            if (i > 0 || _turns[i].imageName != null) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    _turns[i].imageName != null ? '🖼  ${_turns[i].q.isEmpty ? 'Görsel' : _turns[i].q}' : _turns[i].q,
                    style: c.text(13.5, weight: FontWeight.w600, color: c.bg),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            _turnBody(c, _turns[i]),
          ],
          if (!last.loading && last.error == null) ...[
            if (last.related.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(trUpper(tx('İlgili sorular')), style: c.text(10.5, weight: FontWeight.w700, color: c.muted, spacing: 1.2)),
              for (final r in last.related)
                InkWell(
                  onTap: () => _ask(r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(child: Text(r, style: c.text(13.5, weight: FontWeight.w600))),
                        Icon(Icons.add_rounded, size: 18, color: c.muted),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _follow,
              textInputAction: TextInputAction.send,
              style: c.text(14),
              cursorColor: c.ink,
              keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
              decoration: c.input(tx('Devam sorusu sor'), Icons.subdirectory_arrow_right_rounded),
              onSubmitted: (v) {
                final t = v.trim();
                if (t.isEmpty) return;
                _follow.clear();
                _ask(t);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _turnBody(ArconMono c, _Turn t) {
    if (t.loading) {
      return Row(
        children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink)),
          const SizedBox(width: 10),
          Expanded(child: Text(tx('Bilgi bankası ve ARCON sayfalarına bakılıyor…'), style: c.text(13.5, color: c.muted))),
        ],
      );
    }
    if (t.error != null) return Text(t.error!, style: c.text(13.5, color: c.muted));
    // [K12] / [S3] işaretleri metinden çıkarılır; kaynaklar çip olarak altta
    final text = t.answer.replaceAll(RegExp(r'\s*\[(?:K|S)\d+\]'), '');
    Widget chip(IconData icon, String label, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: c.muted),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, weight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MarkdownBody(
          data: text,
          selectable: true,
          styleSheet: MarkdownStyleSheet(p: c.text(14.5, height: 1.5), listBullet: c.text(14.5), strong: c.text(14.5, weight: FontWeight.w800)),
          onTapLink: (_, href, _) {
            if (href != null) launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
          },
        ),
        if (t.kb.isNotEmpty || t.site.isNotEmpty || t.web.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in t.kb) chip(Icons.description_outlined, k.title, () => _openKb(k)),
              for (final s in t.site)
                if (s.path.isNotEmpty) chip(Icons.link_rounded, s.title, () => widget.onOpenPath(context, s.path, s.title)),
              for (final w in t.web)
                if (w.url.isNotEmpty) chip(Icons.public_rounded, w.title, () => launchUrl(Uri.parse(w.url), mode: LaunchMode.externalApplication)),
            ],
          ),
        ],
      ],
    );
  }
}

/// Bilgi bankası kaydı: başlık, içerik (markdown), bağlantı ve dosya (webdeki arama sonucunda açılan kart).
class KbEntryScreen extends StatefulWidget {
  const KbEntryScreen({super.key, required this.session, required this.entry});
  final SessionController session;
  final KbEntry entry;

  @override
  State<KbEntryScreen> createState() => _KbEntryScreenState();
}

class _KbEntryScreenState extends State<KbEntryScreen> {
  bool _downloading = false;

  Future<void> _openFile() async {
    final k = widget.entry;
    if (_downloading || k.filePath.isEmpty) return;
    setState(() => _downloading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await widget.session.api.downloadKbFile(k.filePath);
      final dir = await getTemporaryDirectory();
      final safe = k.fileName.replaceAll(RegExp(r'[^\w.\- ()ğüşıöçĞÜŞİÖÇ]'), '_');
      final f = File('${dir.path}/$safe');
      await f.writeAsBytes(bytes);
      final r = await OpenFilex.open(f.path);
      if (r.type != ResultType.done) messenger.showSnackBar(SnackBar(content: Text(tx('Dosya açılamadı: {0}', [r.message]))));
    } on ArconApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final k = widget.entry;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(tx('Bilgi Bankası'), style: c.text(17, weight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          if (k.category.isNotEmpty) Text(trUpper(k.category), style: c.text(11, weight: FontWeight.w700, color: c.muted, spacing: 1.3)),
          const SizedBox(height: 6),
          Text(k.title, style: c.text(22, weight: FontWeight.w800, height: 1.25)),
          const SizedBox(height: 14),
          if (k.body.trim().isNotEmpty)
            MarkdownBody(
              data: k.body,
              selectable: true,
              styleSheet: MarkdownStyleSheet(p: c.text(15, height: 1.55), listBullet: c.text(15), strong: c.text(15, weight: FontWeight.w800)),
              onTapLink: (_, href, _) {
                if (href != null) launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
              },
            ),
          const SizedBox(height: 20),
          if (k.fileName.isNotEmpty && k.filePath.isNotEmpty)
            c.primaryButton(_downloading ? tx('İndiriliyor…') : tx('Dosyayı aç · {0}', [k.fileName]), busy: _downloading, onPressed: _openFile),
          if (k.linkUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(k.linkUrl), mode: LaunchMode.externalApplication),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.ink,
                side: BorderSide(color: c.line),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(k.linkLabel.isNotEmpty ? k.linkLabel : tx('Bağlantıyı aç'), style: c.text(14.5, weight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
