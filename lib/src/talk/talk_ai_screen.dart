import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../ai/ai_image_generating.dart';
import '../ai/ai_widgets.dart';
import '../ai/chat_controller.dart';
import '../ai/engine_client.dart';
import '../ai/engine_models.dart';
import '../api/api_client.dart';
import '../ui/locale_scope.dart';
import '../ui/theme.dart';
import 'talk_ai_logo.dart';
import 'talk_icons.dart';
import 'talk_share_kinds.dart';
import 'talk_swipe.dart';
import 'talk_theme.dart';
import 'talk_widgets.dart';
import '../i18n/i18n.dart';

/// ARCONNECT'te ARCON AI — WhatsApp'taki Meta AI sohbeti gibi: karşılama + öneri kartları,
/// balonlu sohbet, geçmiş ve gizli sohbet. Webdeki ARCON AI ile aynı hesap ve aynı sohbetler.

/// "ARCON AI" yanındaki onay rozeti: marka renk geçişi (ARCONNECT ile aynı).
Shader _aiBadgeShader(Rect bounds) => const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [ArconAiLogo.magenta, ArconAiLogo.violet],
    ).createShader(bounds);

class TalkAiScreen extends StatefulWidget {
  const TalkAiScreen({
    super.key,
    required this.api,
    required this.name,
    this.engine,
    this.conversationId,
    this.continueConversationId,
    this.private = false,
    this.initialPrompt,
    this.onChatActivity,
    this.resumeLast = false,
  });

  final ArconApi api;

  /// Karşılamadaki ad ("Günaydın, Tuna")
  final String name;
  final EngineClient? engine;
  final String? conversationId;

  /// Karşılama göster ama gönderince bu sohbete ekle (listede silinmemiş ARCON AI).
  final String? continueConversationId;

  /// Gizli sohbet: koyu ekran, ekrandan çıkınca sohbet silinir
  final bool private;

  /// Sohbetler'deki arama kutusundan gelen soru: açılınca hemen sorulur
  final String? initialPrompt;

  /// Konuşulunca sohbet listesine ARCON AI kartı düşsün diye
  final void Function({required String preview, String? conversationId})? onChatActivity;

  /// Id kaybolmuşsa motordeki son sohbeti geri yükle (liste kartı)
  final bool resumeLast;

  @override
  State<TalkAiScreen> createState() => _TalkAiScreenState();
}

class _TalkAiScreenState extends State<TalkAiScreen> {
  late final EngineClient _engine = widget.engine ?? EngineClient(arcon: widget.api);
  late final ChatController _c = ChatController(
    engine: _engine,
    conversationId: widget.conversationId,
    continueConversationId: widget.private ? null : widget.continueConversationId,
    resumeLastIfEmpty: widget.resumeLast && !widget.private,
  );
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _rec = AudioRecorder();
  bool _recording = false;
  bool _recPaused = false;
  DateTime _recMark = DateTime.now();
  Duration _recHold = Duration.zero;
  Timer? _recTick;
  String? _recPath;

  Duration get _recElapsed => _recHold + (_recPaused ? Duration.zero : DateTime.now().difference(_recMark));

  static List<(IconData, String)> get _suggestions => [
    (CupertinoIcons.mail, tx('Profesyonel bir e-posta taslağı yazmama yardım et')),
    (CupertinoIcons.list_bullet, tx('Verimli bir toplantı gündemi hazırla')),
    (CupertinoIcons.chart_bar, tx('Bir sunum için 5 slaytlık plan çıkar')),
    (CupertinoIcons.chat_bubble_text, tx('Bir müşteri şikâyetine kibar bir yanıt yaz')),
    (CupertinoIcons.photo, tx('Etkileyici parfüm standı için görsel üret')),
  ];

  static List<(IconData, String)> get _privateSuggestions => [
    (CupertinoIcons.heart, tx('Bir tartışmadan sonra ne söyleyeceğimi bulmama yardım et')),
    (CupertinoIcons.sun_max, tx('Bana uygun olan bir sabah rutini bulmama yardımcı ol')),
    (CupertinoIcons.money_dollar_circle, tx('Bütçe oluşturma konusunda yardıma ihtiyacım var')),
    (CupertinoIcons.bandage, tx('Sağlığımla ilgili bir sorum var')),
    (CupertinoIcons.lightbulb, tx('Kimsenin haberi olmadan bir sürpriz planlamama yardım et')),
  ];

  @override
  void initState() {
    super.initState();
    _c.load().then((_) {
      if (!mounted) return;
      // Açılışta listeye ekleme — yoksa silinen/temizlenen sohbet hemen geri geliyordu.
      // Liste kartı yalnızca gerçek gönderimde (onChatActivity) güncellenir.
      final q = widget.initialPrompt;
      if (q != null && q.trim().isNotEmpty) _send(q);
    });
  }

  @override
  void dispose() {
    // gizli sohbet: ekrandan çıkınca sunucudan da silinir
    final id = _c.conversationId;
    if (widget.private && id != null) unawaited(_engine.deleteConversation(id).then((_) {}, onError: (_) {}));
    _recTick?.cancel();
    unawaited(_rec.dispose());
    _c.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _openComposerKeyboard() => _focus.requestFocus();

  Future<void> _startRec() async {
    if (_c.sending) return;
    if (!await _rec.hasPermission()) {
      if (mounted) talkToast(context, tx('Sesli mesaj için mikrofon izni gerekli'), error: true);
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/arcon-ai-ses-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100), path: path);
    HapticFeedback.mediumImpact();
    _focus.unfocus();
    setState(() {
      _recording = true;
      _recPaused = false;
      _recHold = Duration.zero;
      _recMark = DateTime.now();
      _recPath = path;
    });
    _recTick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted && !_recPaused) setState(() {});
    });
  }

  Future<void> _toggleRecPause() async {
    if (_recPaused) {
      await _rec.resume();
      if (!mounted) return;
      setState(() {
        _recPaused = false;
        _recMark = DateTime.now();
      });
      return;
    }
    await _rec.pause();
    if (!mounted) return;
    setState(() {
      _recHold += DateTime.now().difference(_recMark);
      _recPaused = true;
    });
  }

  Future<void> _stopRec({required bool send}) async {
    _recTick?.cancel();
    final ms = _recElapsed.inMilliseconds;
    final path = await _rec.stop() ?? _recPath;
    if (!mounted) return;
    setState(() {
      _recording = false;
      _recPaused = false;
      _recPath = null;
    });
    if (path == null) return;
    if (!send || ms < 1000) {
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // geçici dosya yoksa sorun değil
      }
      if (send && mounted) talkToast(context, tx('Sesli mesaj çok kısa'));
      return;
    }
    await _c.attach(path, 'sesli-mesaj.m4a');
    if (mounted) await _send('');
  }

  Future<void> _send([String? text]) async {
    final t = (text ?? _input.text).trim();
    final hasAttach = _c.attachments.any((a) => a.file != null);
    if ((t.isEmpty && !hasAttach) || !_c.canSend) return;
    if (text == null) _input.clear();
    await _c.send(t);
    if (!widget.private) {
      // conversationId null ise listedeki id'yi silme — geçmiş kaybolmasın
      widget.onChatActivity?.call(
        preview: t.isNotEmpty ? t : tx('Ek gönderildi'),
        conversationId: _c.conversationId,
      );
    }
  }

  Future<void> _attach({String? preset}) async {
    _focus.unfocus();
    if (preset == 'camera') {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85);
      if (x != null) unawaited(_c.attach(x.path, x.name, isImage: true));
      return;
    }

    final c = TalkColors.of(context);
    var picked = <File>[];
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: true,
      builder: (ctx) {
        Widget item(String key, IconData icon, Color color, String label) => Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(ctx, key),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: c.dark ? const Color(0xFF2C2C2E) : Colors.white, shape: BoxShape.circle),
                    child: Icon(icon, size: 24, color: color),
                  ),
                  const SizedBox(height: 6),
                  Text(label, style: talkText(12.5, FontWeight.w500, c.ink)),
                ]),
              ),
            );
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            // 1 satır galeri + 2. satırın az bir peeki
            final cell = (MediaQuery.sizeOf(ctx).width - 24 - 8) / 3;
            final galleryH = cell * 1.22;
            return SafeArea(
              top: false,
              bottom: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Row(children: [
                    item('gallery', CupertinoIcons.photo_fill_on_rectangle_fill, const Color(0xFF2F80ED), tx('Fotoğraflar')),
                    item('camera', CupertinoIcons.camera_fill, c.ink, tx('Kamera')),
                    item('file', CupertinoIcons.doc_fill, const Color(0xFF2F80ED), tx('Belge')),
                  ]),
                ),
                SizedBox(
                  height: galleryH,
                  child: TalkGalleryGrid(
                    onChanged: (files) => setSheet(() => picked = files),
                  ),
                ),
                if (picked.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: GestureDetector(
                        onTap: () => Navigator.pop(ctx, 'gallery-send'),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(22)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(
                              picked.length > 1 ? tx('{0} fotoğraf ekle', [picked.length]) : tx('Fotoğraf ekle'),
                              style: talkText(15, FontWeight.w600, c.accentContrast),
                            ),
                            const SizedBox(width: 8),
                            Icon(Icons.send_rounded, size: 18, color: c.accentContrast),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            );
          },
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice == 'gallery-send') {
      for (final f in picked) {
        final name = f.uri.pathSegments.isEmpty ? 'foto.jpg' : f.uri.pathSegments.last;
        unawaited(_c.attach(f.path, name, isImage: true));
      }
      return;
    }
    if (choice == 'file') {
      for (final f in await FilePicker.pickFiles()) {
        final path = f.path;
        if (path != null) unawaited(_c.attach(path, f.name));
      }
      return;
    }
    if (choice == 'camera') {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85);
      if (x != null) unawaited(_c.attach(x.path, x.name, isImage: true));
      return;
    }
    if (choice == 'gallery') {
      final shots = await ImagePicker().pickMultiImage(imageQuality: 85);
      for (final x in shots) {
        unawaited(_c.attach(x.path, x.name, isImage: true));
      }
    }
  }

  Future<void> _pickModel() async {
    if (_c.providers.length < 2) return;
    final c = TalkColors.of(context);
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.dark ? const Color(0xFF1C1C1E) : Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(ArconL10n.t(context, 'Model seç', en: tx('Choose model'), fr: tx('Choisir le modèle')), style: talkText(17, FontWeight.w600, c.ink))),
          for (final p in _c.providers)
            ListTile(
              leading: Icon(p.id == _c.provider ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: c.ink),
              title: Text(p.label, style: talkText(16, FontWeight.w500, c.ink)),
              subtitle: Text(p.model, style: talkText(13, FontWeight.w400, c.muted)),
              onTap: () => Navigator.pop(ctx, p.id),
            ),
        ]),
      ),
    );
    if (id != null) unawaited(_c.selectProvider(id));
  }

  Future<void> _history() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => TalkAiHistoryScreen(engine: _engine)));
    if (id == null || !mounted) return;
    unawaited(Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => TalkAiScreen(
        api: widget.api,
        name: widget.name,
        engine: _engine,
        conversationId: id.isNotEmpty ? id : null,
        onChatActivity: widget.onChatActivity,
      ),
    )));
  }

  void _openPrivate() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => TalkAiScreen(api: widget.api, name: widget.name, engine: _engine, private: true),
      ));

  String get _greeting {
    final h = DateTime.now().hour;
    final hello = h < 5 ? tx('İyi geceler') : (h < 12 ? tx('Günaydın') : (h < 18 ? tx('İyi günler') : tx('İyi akşamlar')));
    final first = widget.name.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? hello : '$hello, $first';
  }

  @override
  Widget build(BuildContext context) {
    final screen = ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final c = TalkColors.of(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Scaffold(
            backgroundColor: widget.private ? const Color(0xFF0A0A0A) : c.msgBg,
            body: Column(children: [
              Container(color: c.chatHead, height: talkSafeTop(context)),
              _head(c),
              Expanded(
                child: GestureDetector(
                  onTap: () => _focus.unfocus(),
                  child: _body(c),
                ),
              ),
              if (_c.error != null && _c.messages.isEmpty)
                Padding(padding: const EdgeInsets.all(12), child: Text(_c.error!, style: talkText(14, FontWeight.w500, TalkColors.danger))),
              AttachmentStrip(controller: _c),
              _composer(c),
            ]),
          ),
        );
      },
    );
    // gizli sohbet her zaman koyu
    if (!widget.private) return screen;
    return Theme(data: arconTheme(Brightness.dark, mono: true), child: screen);
  }

  // ---------- başlık ----------

  Widget _head(TalkColors c) {
    final glass = BoxDecoration(
      color: c.dark ? const Color(0xFF1C1C1E) : Colors.white,
      border: Border.all(color: c.dark ? const Color(0xFF2C2C2E) : const Color(0xFFE6E6E8)),
      boxShadow: c.dark ? null : const [BoxShadow(color: Color(0x12000000), blurRadius: 10, offset: Offset(0, 3))],
    );
    Widget circleBtn(Widget child, VoidCallback onTap, String tip) => Tooltip(
          message: tip,
          child: GestureDetector(
            onTap: onTap,
            child: Container(width: 44, height: 44, alignment: Alignment.center, decoration: glass.copyWith(shape: BoxShape.circle), child: child),
          ),
        );
    final p = _c.currentProvider;
    return Container(
      height: 64,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: c.chatHead,
      child: Row(children: [
        circleBtn(Icon(widget.private ? CupertinoIcons.xmark : CupertinoIcons.chevron_left, size: 22, color: c.ink),
            () => Navigator.of(context).maybePop(), widget.private ? tx('Gizli sohbeti kapat') : tx('Geri')),
        const SizedBox(width: 10),
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.dark ? const Color(0xFF1C1C1E) : Colors.white, shape: BoxShape.circle),
          child: const ArconAiLogo(size: 30),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _pickModel,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                Flexible(child: Text(tx('ARCON AI'), maxLines: 1, style: talkText(17, FontWeight.w600, c.ink, height: 1.25))),
                const SizedBox(width: 4),
                const ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: _aiBadgeShader,
                  child: Icon(CupertinoIcons.checkmark_seal_fill, size: 16, color: Colors.white),
                ),
              ]),
              if (p != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(
                      p.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: talkText(12.5, FontWeight.w400, c.muted),
                    ),
                  ),
                  if (_c.providers.length > 1) Icon(CupertinoIcons.chevron_down, size: 11, color: c.muted),
                ]),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        if (widget.private)
          PopupMenuButton<String>(
            tooltip: tx('Diğer'),
            color: c.popBg,
            offset: const Offset(0, 52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: (v) {
              if (v == 'end') Navigator.of(context).maybePop();
              if (v == 'how') _howPrivate();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'how', child: Text(tx('Nasıl çalışır?'), style: talkText(16, FontWeight.w400, c.ink))),
              PopupMenuItem(value: 'end', child: Text(tx('Gizli sohbeti bitir'), style: talkText(16, FontWeight.w400, TalkColors.danger))),
            ],
            child: IgnorePointer(child: circleBtn(Icon(Icons.more_horiz, size: 24, color: c.ink), () {}, tx('Diğer'))),
          )
        else
          Container(
            height: 44,
            decoration: glass.copyWith(borderRadius: BorderRadius.circular(22)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: tx('Sohbet geçmişi'), onPressed: _history, icon: Icon(CupertinoIcons.clock, size: 24, color: c.ink)),
              IconButton(
                tooltip: tx('Gizli sohbet'),
                onPressed: _openPrivate,
                icon: TalkPrivateChatIcon(size: 24, color: c.ink),
              ),
            ]),
          ),
      ]),
    );
  }

  void _howPrivate() => showCupertinoDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(tx('Gizli sohbet')),
          content: Text(tx('Bu sohbet geçmişte görünmez. Ekrandan çıktığında mesajlar sunucudan silinir.')),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: Text(tx('Tamam')))],
        ),
      );

  // ---------- içerik ----------

  Widget _card(TalkColors c, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: c.dark ? const Color(0xFF1C1C1E) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _c.sending ? null : () => _send(text),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(children: [
                Icon(icon, size: 22, color: c.ink),
                const SizedBox(width: 14),
                Expanded(child: Text(text, style: talkText(16, FontWeight.w400, c.ink, height: 1.3))),
              ]),
            ),
          ),
        ),
      );

  Widget _body(TalkColors c) {
    if (_c.loading) return Center(child: CupertinoActivityIndicator(color: c.muted));
    if (_c.messages.isEmpty) return widget.private ? _privateWelcome(c) : _welcome(c);
    final items = _c.messages.reversed.toList();
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      itemCount: items.length + 1,
      itemBuilder: (_, i) => i == items.length ? _intro(c) : _bubble(c, items[i]),
    );
  }

  Widget _welcome(TalkColors c) => ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 24), children: [
        const Center(child: ArconAiLogo(size: 96, animated: true)),
        const SizedBox(height: 22),
        Text(_greeting, textAlign: TextAlign.center, style: talkText(26, FontWeight.w700, c.ink, letterSpacing: -0.3)),
        const SizedBox(height: 32),
        for (final (icon, text) in _suggestions) _card(c, icon, text),
      ]);

  Widget _privateWelcome(TalkColors c) => ListView(padding: const EdgeInsets.fromLTRB(20, 56, 20, 24), children: [
        Center(
          child: Stack(alignment: Alignment.center, children: [
            Icon(CupertinoIcons.lock_fill, size: 58, color: c.ink),
            Padding(padding: const EdgeInsets.only(top: 16), child: Icon(CupertinoIcons.sparkles, size: 20, color: c.accentContrast)),
          ]),
        ),
        const SizedBox(height: 22),
        Text(tx('Bu sohbeti yalnızca siz görebilirsiniz'), textAlign: TextAlign.center, style: talkText(23, FontWeight.w700, c.ink, letterSpacing: -0.3)),
        const SizedBox(height: 10),
        Center(
          child: GestureDetector(
            onTap: _howPrivate,
            child: Text(tx('Nasıl çalışır?'), style: talkText(17, FontWeight.w600, c.ink).copyWith(decoration: TextDecoration.underline)),
          ),
        ),
        const SizedBox(height: 48),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(10)),
            child: Text(tx('Ekrandan çıktığınızda mesajlar silinir.'), style: talkText(13.5, FontWeight.w400, c.muted)),
          ),
        ),
        const SizedBox(height: 26),
        for (final (icon, text) in _privateSuggestions) _card(c, icon, text),
      ]);

  /// İlk mesajın üstü: gün ve yapay zekâ uyarısı
  Widget _intro(TalkColors c) => Column(children: [
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: c.dark ? const Color(0xFF1C1C1E) : Colors.white, borderRadius: BorderRadius.circular(10)),
          child: Text(ArconL10n.t(context, 'Bugün', en: tx('Today'), fr: tx('Aujourd’hui')), style: talkText(13, FontWeight.w600, c.ink)),
        ),
        if (!widget.private)
          Container(
            margin: const EdgeInsets.fromLTRB(30, 0, 30, 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: c.dark ? const Color(0xFF1C1C1E) : const Color(0xFFFDFDFC), borderRadius: BorderRadius.circular(12)),
            child: Text(
              ArconL10n.t(
                context,
                'Mesajlar yapay zekâ tarafından oluşturulur. Bazı mesajlar yanlış veya eksik olabilir.',
                en: tx('Messages are generated by AI. Some may be inaccurate or incomplete.'),
                fr: tx('Les messages sont générés par l’IA. Certains peuvent être inexacts ou incomplets.'),
              ),
              textAlign: TextAlign.center,
              style: talkText(13.5, FontWeight.w400, c.ink, height: 1.4),
            ),
          ),
      ]);

  Widget _bubble(TalkColors c, EngineMessage m) {
    if (!m.isUser && ChatController.looksLikeLeakedInstruction(m.content) && m.error == null) {
      return const SizedBox.shrink();
    }
    final w = MediaQuery.sizeOf(context).width;
    if (m.isUser) {
      final t = m.at;
      final time = t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      return Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 48),
        child: Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: m.content));
              talkToast(context, ArconL10n.t(context, 'Kopyalandı', en: tx('Copied'), fr: tx('Copié')));
            },
            child: Container(
              constraints: BoxConstraints(maxWidth: w * 0.8),
              padding: const EdgeInsets.fromLTRB(14, 9, 10, 7),
              decoration: BoxDecoration(
                color: c.bubbleOut,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(5),
                ),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                if (m.attachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: [
                      for (final f in m.attachments)
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(fileIcon(f.name, f.mimeType), size: 16, color: c.bubbleOutInk),
                          const SizedBox(width: 4),
                          Flexible(child: Text(f.name, overflow: TextOverflow.ellipsis, style: talkText(13, FontWeight.w500, c.bubbleOutInk))),
                        ]),
                    ]),
                  ),
                Wrap(crossAxisAlignment: WrapCrossAlignment.end, alignment: WrapAlignment.end, spacing: 8, children: [
                  Text(m.content, style: talkText(16.5, FontWeight.w400, c.bubbleOutInk, height: 1.35)),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(time, style: talkText(11.5, FontWeight.w400, c.bubbleOutInk.withValues(alpha: 0.6))),
                    const SizedBox(width: 3),
                    TalkIcon(TalkSvg.ticks, width: 16, height: 11, color: c.bubbleOutInk.withValues(alpha: 0.6)),
                  ]),
                ]),
              ]),
            ),
          ),
        ),
      );
    }
    // Görsel üretilirken ChatGPT tarzı nokta animasyonu (balon dışında, solda)
    // generatingImage bayrağı gecikse bile status "Görsel oluşturuyor…" ise kartı göster
    final imageBusy = (m.generatingImage || ChatController.statusLooksLikeImage(m.status)) &&
        !m.hasImageArtifact &&
        m.error == null;
    if (imageBusy) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10, right: 28, left: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AiImageGeneratingCard(progress: m.imageProgress, size: (w * 0.72).clamp(220.0, 300.0)),
        ),
      );
    }
    // Bekleme / model değişimi durumu
    if (m.content.isEmpty && m.error == null && !m.hasImageArtifact && m.streaming && (m.status?.isNotEmpty ?? false)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8, right: 48, left: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(m.status!, style: talkText(14, FontWeight.w400, c.muted, height: 1.35)),
        ),
      );
    }
    // İlk token gelene kadar boş/spinner balon gösterme — yazı başlayınca kart açılsın
    if (m.content.isEmpty && m.error == null && !m.hasImageArtifact) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 20),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: w * 0.86),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(color: c.bubbleIn, borderRadius: BorderRadius.circular(20)),
          child: MessageBubble(message: m, engine: _engine, conversationId: _c.conversationId ?? '', showHeader: false),
        ),
      ),
    );
  }

  // ---------- yazma alanı (sohbet ekranıyla aynı WhatsApp düzeni) ----------

  Widget _composer(TalkColors c) {
    final bottomPad = MediaQuery.paddingOf(context).bottom * (MediaQuery.viewInsetsOf(context).bottom > 0 ? 0 : 1);
    return Container(
      padding: EdgeInsets.fromLTRB(8, 6, 8, 8 + bottomPad),
      color: c.composerArea,
      child: Row(
        key: const ValueKey('ai-composer-bar'),
        crossAxisAlignment: CrossAxisAlignment.end,
        children: _recording
            ? [Expanded(child: _recordingBar(c))]
            : [
                _composerIcon(c, Icons.add, tx('Ekle'), _c.sending ? null : _attach, size: 30),
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
                    decoration: BoxDecoration(
                      color: c.composerBar,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: c.composerBorder, width: 0.6),
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _openComposerKeyboard,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 9, 10, 9),
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: 8000,
                          enabled: !_c.sending,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          textCapitalization: TextCapitalization.sentences,
                          style: talkText(16.5, FontWeight.w400, c.ink, height: 1.3),
                          cursorColor: c.ink,
                          onTap: _openComposerKeyboard,
                          decoration: InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            counterText: '',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: widget.private ? tx("ARCON AI'a gizli olarak sorun") : null,
                            hintMaxLines: 1,
                            hintStyle: talkText(14, FontWeight.w400, c.muted, height: 1.2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (_, v, _) {
                    if (_c.sending) {
                      return Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Tooltip(
                          message: tx('Durdur'),
                          child: GestureDetector(
                            onTap: _c.stop,
                            child: Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                              child: Icon(CupertinoIcons.stop_fill, size: 18, color: c.accentContrast),
                            ),
                          ),
                        ),
                      );
                    }
                    final empty = v.text.trim().isEmpty && _c.attachments.isEmpty;
                    return Row(mainAxisSize: MainAxisSize.min, children: [
                      if (empty) _composerIcon(c, CupertinoIcons.camera, tx('Kamera'), () => _attach(preset: 'camera'), size: 26),
                      Padding(
                        padding: EdgeInsets.only(left: empty ? 2 : 8),
                        child: Tooltip(
                          message: empty ? tx('Sesli mesaj') : tx('Gönder'),
                          child: GestureDetector(
                            onTap: empty ? _startRec : (_c.canSend ? () => _send() : null),
                            child: Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                              child: empty
                                  ? Icon(CupertinoIcons.mic_fill, size: 21, color: c.accentContrast)
                                  : Icon(CupertinoIcons.arrow_up, size: 22, color: c.accentContrast),
                            ),
                          ),
                        ),
                      ),
                    ]);
                  },
                ),
              ],
      ),
    );
  }

  Widget _composerIcon(TalkColors c, IconData icon, String tip, VoidCallback? onTap, {double size = 26}) => Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(width: 44, height: 40, child: Center(child: Icon(icon, size: size, color: c.ink))),
        ),
      );

  Widget _recRound(Color bg, Widget child, VoidCallback onTap, {double size = 44}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: child,
        ),
      );

  Widget _recordingBar(TalkColors c) {
    final secs = _recElapsed.inSeconds;
    final clock = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Row(children: [
          SizedBox(width: 64, child: Text(clock, style: talkText(19, FontWeight.w500, c.ink, height: 1))),
          Expanded(
            child: Text(
              _recPaused
                  ? ArconL10n.t(context, 'Duraklatıldı', en: tx('Paused'), fr: tx('En pause'))
                  : ArconL10n.t(context, 'Kaydediliyor…', en: tx('Recording…'), fr: tx('Enregistrement…')),
              style: talkText(15, FontWeight.w400, c.muted),
            ),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 2),
        child: Row(children: [
          Tooltip(
            message: tx('Sil'),
            child: _recRound(
              c.dark ? const Color(0xFF3A1D24) : const Color(0xFFFDE4EA),
              const Icon(CupertinoIcons.delete, size: 23, color: Color(0xFFE11D48)),
              () => _stopRec(send: false),
              size: 46,
            ),
          ),
          Expanded(
            child: Center(
              child: Tooltip(
                message: _recPaused ? tx('Devam et') : tx('Duraklat'),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleRecPause,
                  child: SizedBox(
                    width: 56,
                    height: 46,
                    child: _recPaused
                        ? const Icon(CupertinoIcons.mic_fill, size: 26, color: Color(0xFFE11D48))
                        : Icon(CupertinoIcons.pause_fill, size: 28, color: c.ink),
                  ),
                ),
              ),
            ),
          ),
          Tooltip(
            message: tx('Gönder'),
            child: _recRound(c.accent, Icon(Icons.send_rounded, size: 22, color: c.accentContrast), () => _stopRec(send: true), size: 46),
          ),
        ]),
      ),
    ]);
  }
}

/// ARCON AI sohbet geçmişi: ara, aç, yeniden adlandır, sil. Seçilen sohbetin id'sini döner (0 = yeni sohbet).
class TalkAiHistoryScreen extends StatefulWidget {
  const TalkAiHistoryScreen({super.key, required this.engine});
  final EngineClient engine;

  @override
  State<TalkAiHistoryScreen> createState() => _TalkAiHistoryScreenState();
}

class _TalkAiHistoryScreenState extends State<TalkAiHistoryScreen> {
  List<EngineConversation>? _items;
  String? _error;
  String _q = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = _q.trim().isEmpty ? await widget.engine.conversations() : await widget.engine.search(_q.trim());
      if (mounted) setState(() => _items = list);
    } on ArconApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _delete(EngineConversation conv) async {
    final prev = List<EngineConversation>.from(_items ?? const []);
    setState(() => _items = [...prev]..removeWhere((c) => c.id == conv.id));
    try {
      await widget.engine.deleteConversation(conv.id);
    } on ArconApiException catch (e) {
      if (mounted) {
        setState(() => _items = prev);
        talkToast(context, e.message, error: true);
      }
    }
  }

  Future<void> _actions(EngineConversation conv) async {
    final a = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(conv.title),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'rename'),
            child: Text(ArconL10n.t(context, 'Yeniden adlandır', en: tx('Rename'), fr: tx('Renommer'))),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: Text(ArconL10n.t(context, 'Sil', en: tx('Delete'), fr: tx('Supprimer'))),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: Text(ArconL10n.t(context, 'Vazgeç', en: tx('Cancel'), fr: tx('Annuler'))),
        ),
      ),
    );
    if (!mounted || a == null) return;
    try {
      if (a == 'delete') {
        await _delete(conv);
        return;
      }
      final ctrl = TextEditingController(text: conv.title);
      final name = await showCupertinoDialog<String>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(ArconL10n.t(context, 'Yeniden adlandır', en: tx('Rename'), fr: tx('Renommer'))),
          content: Padding(padding: const EdgeInsets.only(top: 10), child: CupertinoTextField(controller: ctrl, autofocus: true)),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ArconL10n.t(context, 'Vazgeç', en: tx('Cancel'), fr: tx('Annuler'))),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(ArconL10n.t(context, 'Kaydet', en: tx('Save'), fr: tx('Enregistrer'))),
            ),
          ],
        ),
      );
      if (name == null || name.isEmpty) return;
      await widget.engine.rename(conv.id, name);
      await _load();
    } on ArconApiException catch (e) {
      if (mounted) talkToast(context, e.message, error: true);
    }
  }

  String _when(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(l.year, l.month, l.day)).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    if (days == 0) return '${two(l.hour)}:${two(l.minute)}';
    if (days < 7) return talkDayLabel(l, context);
    return '${two(l.day)}.${two(l.month)}.${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = TalkColors.of(context);
    final items = _items;
    return Scaffold(
      backgroundColor: c.rail,
      appBar: AppBar(
        backgroundColor: c.rail,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(tx('Sohbet geçmişi'), style: talkText(17, FontWeight.w600, c.ink)),
        actions: [
          IconButton(tooltip: tx('Yeni sohbet'), onPressed: () => Navigator.pop(context, ''), icon: Icon(CupertinoIcons.square_pencil, color: c.ink)),
        ],
      ),
      body: Column(children: [
        Container(
          height: 40,
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: c.searchBg, borderRadius: BorderRadius.circular(999)),
          child: Row(children: [
            Icon(CupertinoIcons.search, size: 20, color: c.muted),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                onChanged: (v) {
                  _q = v;
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), _load);
                },
                style: talkText(17, FontWeight.w400, c.ink),
                cursorColor: c.ink,
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: tx('Sohbetlerde ara'),
                  hintStyle: talkText(17, FontWeight.w400, c.muted),
                ),
              ),
            ),
          ]),
        ),
        Expanded(
          child: items == null
              ? Center(
                  child: _error == null
                      ? CupertinoActivityIndicator(color: c.muted)
                      : Text(_error!, textAlign: TextAlign.center, style: talkText(15, FontWeight.w400, c.muted)),
                )
              : items.isEmpty
                  ? Center(child: Text(_q.isEmpty ? tx('Henüz sohbet yok') : tx('Sonuç yok'), style: talkText(15, FontWeight.w400, c.muted)))
                  : RefreshIndicator.adaptive(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final conv = items[i];
                          return TalkSwipeActions(
                            key: ValueKey('ai-hist-${conv.id}'),
                            actionWidth: 88,
                            actions: [
                              TalkSwipeAction(
                                icon: CupertinoIcons.trash_fill,
                                label: tx('Sil'),
                                color: const Color(0xFFE11D48),
                                onTap: () => _delete(conv),
                              ),
                            ],
                            child: InkWell(
                              onTap: () => Navigator.pop(context, conv.id),
                              onLongPress: () => _actions(conv),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 20),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(0, 14, 16, 14),
                                  decoration: BoxDecoration(
                                    color: c.rail,
                                    border: Border(bottom: BorderSide(color: c.rowLine, width: 0.6)),
                                  ),
                                  child: Row(children: [
                                    Icon(CupertinoIcons.chat_bubble, size: 20, color: c.muted),
                                    const SizedBox(width: 14),
                                    Expanded(child: Text(conv.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: talkText(16.5, FontWeight.w500, c.ink))),
                                    const SizedBox(width: 8),
                                    Text(_when(conv.updatedAt), style: talkText(14, FontWeight.w400, c.muted)),
                                  ]),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}
