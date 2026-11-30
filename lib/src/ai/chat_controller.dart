import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import 'engine_client.dart';
import 'engine_models.dart';
import '../i18n/i18n.dart';

/// Yüklenmekte olan / hazır ek.
class PendingAttachment {
  PendingAttachment(this.name, {this.isImage = false, this.localPath});
  final String name;
  final bool isImage;
  final String? localPath;
  EngineFile? file;
  String? error;
  bool get uploading => file == null && error == null;
}

/// Tek bir sohbetin durumu: mesajlar, akan cevap, ekler, model seçimi.
class ChatController extends ChangeNotifier {
  // ignore: prefer_initializing_formals
  ChatController({
    required this.engine,
    String? conversationId,
    this.projectId,
    this.resumeLastIfEmpty = false,
    /// Mesajları yükleme; yalnızca gönderimde bu id'ye ekle (FAB karşılama → mevcut sohbet).
    String? continueConversationId,
  })  : _conversationId = conversationId,
        _continueConversationId = continueConversationId;

  final EngineClient engine;
  final String? projectId;
  /// conversationId yoksa motordeki en son sohbeti aç (liste kartından dönüş)
  final bool resumeLastIfEmpty;
  String? _conversationId;
  /// Karşılama ekranında geçmiş gösterme; ilk gönderide bu sohbete yaz.
  String? _continueConversationId;
  String title = tx('Yeni sohbet');
  final List<EngineMessage> messages = [];
  final List<PendingAttachment> attachments = [];
  List<EngineProvider> providers = const [];
  String provider = 'chatgpt';
  bool loading = false;
  bool sending = false;
  String? error;
  Completer<void>? _cancel;

  /// Provider başına sohbet id — Sora ile ChatGPT geçmişi karışmasın.
  final Map<String, String?> _conversationByProvider = {};

  /// stop() kullanıcı mı kesti, yoksa metin-retry için mi sessizce kesildi.
  bool _silentAbort = false;

  /// CRITICAL sızıntılı eski sohbet — sonraki gönderimde yeni conversation aç.
  bool _forceNewConversation = false;

  String? get conversationId => _conversationId;
  bool get canSend => !sending && !attachments.any((a) => a.uploading);

  EngineProvider? get currentProvider {
    for (final p in providers) {
      if (p.id == provider) return p;
    }
    return null;
  }

  /// Video üretimi (Sora vb.) metin sohbetiyle aynı thread'i paylaşmamalı.
  bool isIsolatedProvider(String id) {
    final s = id.toLowerCase();
    if (s.contains('sora')) return true;
    for (final p in providers) {
      if (p.id == id && p.label.toLowerCase().contains('sora')) return true;
    }
    return false;
  }

  void _stashConversationFor(String providerId) {
    _conversationByProvider[providerId] = _conversationId;
  }

  void _resetThread({String? conversationId, String newTitle = 'Yeni sohbet'}) {
    if (sending) stop(silent: true);
    messages.clear();
    attachments.clear();
    error = null;
    title = newTitle;
    _conversationId = conversationId;
    _forceNewConversation = false;
  }

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      providers = (await engine.providers()).where((p) => p.configured).toList();
      // Varsayılan: ChatGPT grubu (new_chatbot)
      if (providers.any((p) => p.id == 'chatgpt')) {
        provider = 'chatgpt';
      } else if (providers.any((p) => p.id == 'openai')) {
        provider = 'openai';
      } else if (providers.isNotEmpty && !providers.any((p) => p.id == provider)) {
        provider = providers.first.id;
      }
      // Not: sunucudaki "en son sohbet"i otomatik açma — silinen/temizlenen geçmiş geri geliyordu.
      if (_conversationId != null) {
        final (conv, msgs) = await engine.conversation(_conversationId!);
        title = conv.title;
        final clean = [
          for (final m in msgs)
            if (!_looksLikeLeakedInstruction(m.content) &&
                (m.isUser || m.content.trim().isNotEmpty || m.hasImageArtifact || (m.error != null && m.error!.isNotEmpty)))
              m,
        ];
        messages
          ..clear()
          ..addAll(clean);
        // Kirli thread: id'yi KORU (geçmiş görünsün); yalnızca sonraki gönderimde yeni sohbet
        if (_threadLooksBroken(clean)) {
          _forceNewConversation = true;
        }
      }
      _stashConversationFor(provider);
    } on ArconApiException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> selectProvider(String id) async {
    if (id == provider) return;
    final previous = provider;
    _stashConversationFor(previous);

    final crossingIsolation = isIsolatedProvider(id) || isIsolatedProvider(previous);
    provider = id;

    if (!crossingIsolation) {
      notifyListeners();
      return;
    }

    // Sora: her zaman boş / kendi thread'i — ChatGPT geçmişini asla gösterme.
    if (isIsolatedProvider(id)) {
      final stored = _conversationByProvider[id];
      if (stored == null || stored.isEmpty) {
        _resetThread();
        _forceNewConversation = true;
        notifyListeners();
        return;
      }
      // Sora'ya ait eski id varsa bile mesajları yüklemeden yeni üretim için temiz başla
      _resetThread();
      _forceNewConversation = true;
      notifyListeners();
      return;
    }

    // Sora'dan metin modele dönüş: varsa o modele ait sohbeti yükle.
    final stored = _conversationByProvider[id];
    if (stored == null || stored.isEmpty) {
      _resetThread();
      _forceNewConversation = true;
      notifyListeners();
      return;
    }

    _resetThread(conversationId: stored);
    loading = true;
    notifyListeners();
    try {
      final (conv, msgs) = await engine.conversation(stored);
      if (provider != id) return;
      title = conv.title;
      final clean = [
        for (final m in msgs)
          if (!_looksLikeLeakedInstruction(m.content) &&
              (m.isUser || m.content.trim().isNotEmpty || m.hasImageArtifact || (m.error != null && m.error!.isNotEmpty)))
            m,
      ];
      messages
        ..clear()
        ..addAll(clean);
      if (_threadLooksBroken(clean)) _forceNewConversation = true;
    } on ArconApiException catch (e) {
      error = e.message;
      _resetThread();
      _forceNewConversation = true;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> attach(String path, String name, {bool isImage = false}) async {
    final a = PendingAttachment(name, isImage: isImage, localPath: path);
    attachments.add(a);
    notifyListeners();
    try {
      a.file = await engine.upload(path, name);
    } on ArconApiException catch (e) {
      a.error = e.message;
    }
    notifyListeners();
  }

  void removeAttachment(PendingAttachment a) {
    attachments.remove(a);
    notifyListeners();
  }

  void stop({bool silent = false}) {
    _silentAbort = silent;
    if (_cancel != null && !_cancel!.isCompleted) _cancel!.complete();
  }

  /// Kullanıcı yeni görsel üretimi istedi mi?
  /// "Bu görsel sence nasıl" gibi yorum sorularını üretim sayma.
  static bool looksLikeImageRequest(String text) {
    final s = text.toLowerCase().trim();
    if (s.isEmpty) return false;

    final mentionsVisual = s.contains('görsel') ||
        s.contains('gorsel') ||
        s.contains('resim') ||
        s.contains('fotoğraf') ||
        s.contains('fotograf') ||
        s.contains('image') ||
        s.contains('dall-e') ||
        s.contains('dalle') ||
        s.contains('illustration') ||
        s.contains('parfüm') ||
        s.contains('parfum') ||
        s.contains('logo') ||
        s.contains('afiş') ||
        s.contains('afis') ||
        s.contains('poster') ||
        s.contains('banner') ||
        s.contains('mockup') ||
        s.contains('ambalaj');

    final wantsGenerate = s.contains('üret') ||
        s.contains('uret') ||
        s.contains('oluştur') ||
        s.contains('olustur') ||
        s.contains('generate') ||
        s.contains('create') ||
        RegExp(r'\b(draw|paint|illustrat)\w*\b').hasMatch(s) ||
        s.contains('çiz') ||
        s.contains('ciz') ||
        RegExp(r'(bir\s+)?(görsel|gorsel|resim|image)\s*(yap|hazırla|hazirla)\b').hasMatch(s);

    // Yorum / değerlendirme: görselden bahsetse de üretim değil
    final isOpinion = RegExp(
      r'(sence|nasıl|nasil|ne dersin|beğen|begen|düşün|dusun|yorum|analiz|'
      r'hakkında|hakkinda|iyi mi|kötü mü|kotu mu|güzel mi|guzel mi|'
      r'what do you think|how (is|does|do)|critique|review)',
    ).hasMatch(s);

    if (isOpinion && !wantsGenerate) return false;
    if (wantsGenerate && mentionsVisual) return true;
    if (wantsGenerate && RegExp(r'\b(draw|paint|illustrat|çiz|ciz)\w*\b').hasMatch(s)) return true;
    // "görsel üret" kısa kalıpları
    if (mentionsVisual && wantsGenerate) return true;
    return false;
  }

  /// "Tekrar dene" / "yeniden dene" gibi kısa retry.
  static bool _isRetryPhrase(String text) {
    final s = text.toLowerCase().trim().replaceAll(RegExp(r'[!?.]+$'), '');
    return RegExp(r'^(tekrar|yeniden)(\s+(dene|üret|uret|oluştur|olustur))?$').hasMatch(s) ||
        RegExp(r'^(try again|retry|again)$').hasMatch(s) ||
        s == 'bir daha dene' ||
        s == 'yine dene';
  }

  static bool _looksLikeImageFailure(String content) {
    final c = content.toLowerCase();
    return c.contains('görsel oluşturulamadı') ||
        c.contains('gorsel olusturulamadi') ||
        c.contains('image could not') ||
        c.contains('failed to generate') ||
        c.contains('couldn\'t generate') ||
        (c.contains('görsel') && (c.contains('oluşturulamadı') || c.contains('üretemedim') || c.contains('başarısız')));
  }

  /// Önceki mesajlar görsel üretimi / başarısız görsel bağlamında mı?
  bool _contextWantsImage() {
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (m.isUser) return looksLikeImageRequest(m.content);
      if (m.hasImageArtifact) return true;
      if (_looksLikeImageFailure(m.content)) return true;
    }
    return false;
  }

  bool _wantsImageGeneration(String text) =>
      looksLikeImageRequest(text) || (_isRetryPhrase(text) && _contextWantsImage());

  static String friendlyError(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('429') || s.contains('rate limit') || s.contains('too many requests')) {
      return tx('Model kotası doldu. Yaklaşık 1 dk bekleyip tekrar dene.');
    }
    if (s.contains('401') || s.contains('unauthorized')) {
      return tx('Oturum doğrulanamadı. Yeniden giriş yapmayı dene.');
    }
    if (s.contains('503') || s.contains('overloaded') || s.contains('capacity')) {
      return tx('Model şu an yoğun. Biraz sonra tekrar dene.');
    }
    if (raw.startsWith('OpenAI HTTP ') || raw.startsWith('HTTP ')) {
      return tx('Yanıt alınamadı ({0}). Biraz sonra tekrar dene.', [raw]);
    }
    return raw;
  }

  static bool _isRateLimit(String raw) {
    final s = raw.toLowerCase();
    return s.contains('429') ||
        s.contains('rate limit') ||
        s.contains('too many requests') ||
        s.contains('kota') ||
        s.contains('çok yoğun') ||
        s.contains('cok yogun') ||
        s.contains('quota');
  }

  static bool _isImageOpinion(String text) {
    final s = text.toLowerCase();
    final mentionsVisual = s.contains('görsel') ||
        s.contains('gorsel') ||
        s.contains('resim') ||
        s.contains('foto') ||
        s.contains('image') ||
        s.contains('bu');
    final isOpinion = RegExp(
      r'(sence|nasıl|nasil|ne dersin|beğen|begen|düşün|dusun|yorum|analiz|'
      r'hakkında|hakkinda|iyi mi|kötü mü|kotu mu|güzel mi|guzel mi|'
      r'what do you think|how (is|does|do)|critique|review)',
    ).hasMatch(s);
    return mentionsVisual && isOpinion && !looksLikeImageRequest(text);
  }

  bool get _threadHasImage => messages.any((m) => !m.isUser && m.hasImageArtifact);

  /// Motora giden metin: yorumda yeni görsel üretme; görsel istekte generate_image zorla.
  /// İngilizce CRITICAL önek kullanma — sohbete sızıp yanıt gibi görünüyordu.
  String _apiMessage(String userText, {bool strictTextOnly = false, bool forceImage = false}) {
    if (forceImage) {
      return 'Kullanıcı yeni bir görsel istiyor. Mutlaka generate_image aracını çağır. '
          'Görsel dosyası üretilmeli. Ürettikten sonra açıklama, tarif, stil önerisi veya '
          'ek cümle YAZMA — yanıt metni boş kalsın; görsel kart olarak zaten gösterilir.\n\nİstek: $userText';
    }
    final opinion = _isImageOpinion(userText) && _threadHasImage && !looksLikeImageRequest(userText);
    if (!opinion && !strictTextOnly) return userText;
    if (strictTextOnly) {
      // Araç çağırma; düz metin. Öneki modele "yanıt" diye yutturmamak için kısa tut.
      return tx('{0}\n\n(Not: Bu turda görsel üretme; yalnızca metin cevap ver.)', [userText]);
    }
    return tx('Yeni görsel üretme. Sohbetteki son görseli değerlendir; yalnızca metin yanıt ver.\n\n{0}', [userText]);
  }

  /// Sızmış talimat / boş yanıt temizliği (UI'da da gizlenir)
  static bool looksLikeLeakedInstruction(String content) {
    final c = content.trim();
    if (c.isEmpty) return false;
    final low = c.toLowerCase();
    return low.startsWith('critical:') ||
        low.contains('do not call image generation') ||
        low.contains('kullanıcı sorusu:') ||
        (low.contains('dall-e') && low.contains('reply with text only')) ||
        (low.contains('(not: bu turda görsel üretme') || low.contains('(not: bu turda gorsel uretme'));
  }

  static bool _looksLikeLeakedInstruction(String content) => looksLikeLeakedInstruction(content);

  /// Yalnızca sızmış CRITICAL talimat → thread zehirli (geçici 404/kota bozmaz)
  static bool _threadLooksBroken(List<EngineMessage> msgs) =>
      msgs.any((m) => _looksLikeLeakedInstruction(m.content));

  /// Sunucu status / araç etiketi görsel üretimi mi? (ör. "Görsel oluşturuyor…")
  static bool statusLooksLikeImage(String? label) {
    final s = (label ?? '').toLowerCase();
    if (s.isEmpty) return false;
    return s.contains('görsel oluştur') ||
        s.contains('gorsel olustur') ||
        s.contains('görseli düzen') ||
        s.contains('gorseli duzen') ||
        s.contains('görsel üret') ||
        s.contains('gorsel uret') ||
        s.contains('generating image') ||
        s.contains('creating image') ||
        s.contains('image generation');
  }

  /// Yalnızca gerçek görsel üretim araçları — "image" tek başına (vision/mime) kesmesin.
  static bool _eventLooksLikeImage(EngineEvent ev) {
    if (statusLooksLikeImage(ev.label)) return true;
    if (ev.type == 'image_start' || ev.type == 'image') return true;
    final blob = '${ev.capability} ${ev.label} ${ev.data}'.toLowerCase();
    return blob.contains('dall') ||
        blob.contains('imagen') ||
        blob.contains('generate_image') ||
        blob.contains('image_gen') ||
        blob.contains('create_image') ||
        blob.contains('image_start') ||
        blob.contains('görsel üret') ||
        blob.contains('gorsel uret') ||
        blob.contains('görsel oluştur') ||
        blob.contains('gorsel olustur') ||
        (blob.contains('image') && (blob.contains('generat') || blob.contains('creat') || blob.contains('üret') || blob.contains('uret') || blob.contains('oluştur') || blob.contains('olustur')));
  }

  static double? _progressOf(Map<String, dynamic> data) {
    final p = data['progress'] ?? data['percent'] ?? data['pct'] ?? data['percentage'];
    if (p is! num) return null;
    final v = p.toDouble();
    return (v > 1 ? v / 100 : v).clamp(0.0, 0.99);
  }

  /// FAB karşılama: geçmişi ekrana basmadan id tut; ilk gönderide geçmişi yükle.
  Future<bool> _hydrateContinueIfNeeded() async {
    final continueId = _continueConversationId;
    if (_conversationId != null || continueId == null || continueId.isEmpty) return false;
    _continueConversationId = null;
    try {
      final (conv, msgs) = await engine.conversation(continueId);
      final clean = [
        for (final m in msgs)
          if (!_looksLikeLeakedInstruction(m.content) &&
              (m.isUser || m.content.trim().isNotEmpty || m.hasImageArtifact || (m.error != null && m.error!.isNotEmpty)))
            m,
      ];
      if (_threadLooksBroken(clean)) return false;
      _conversationId = continueId;
      title = conv.title;
      messages
        ..clear()
        ..addAll(clean);
      _stashConversationFor(provider);
      notifyListeners();
      return true;
    } on ArconApiException {
      return false;
    }
  }

  Future<void> send(String text) async {
    text = text.trim();
    final ready = attachments.where((a) => a.file != null).map((a) => a.file!).toList();
    // Metin veya ek yoksa gönderme (sesli mesaj yalnız ek ile gelebilir)
    if ((text.isEmpty && ready.isEmpty) || !canSend) return;
    attachments.clear();
    error = null;
    final wantImage = _wantsImageGeneration(text);
    // Yalnızca CRITICAL sızıntılı geçmişte yeni sohbet; hata/404'te id koru
    var startFresh = _forceNewConversation || _threadLooksBroken(messages);

    sending = true;
    _cancel = Completer<void>();
    notifyListeners();

    final bot = EngineMessage(id: 0, role: 'assistant', content: '')
      ..streaming = true
      ..generatingImage = wantImage;

    try {
      if (startFresh) {
        _conversationId = null;
        _continueConversationId = null;
        _forceNewConversation = false;
        messages.clear();
      } else if (messages.isEmpty && _continueConversationId != null) {
        // Karşılama → yazınca: listedeki aynı sohbetin geçmişini göster, sonra ekle
        await _hydrateContinueIfNeeded();
        startFresh = _forceNewConversation || _threadLooksBroken(messages);
        if (startFresh) {
          _conversationId = null;
          _continueConversationId = null;
          _forceNewConversation = false;
          messages.clear();
        }
      }

      _conversationId ??= _continueConversationId;
      _continueConversationId = null;
      _conversationId ??= (await engine.createConversation(projectId: projectId)).id;
      _stashConversationFor(provider);

      final user = EngineMessage(id: 0, role: 'user', content: text, attachments: ready);
      messages.addAll([user, bot]);
      notifyListeners();

      final ids = [for (final f in ready) f.id];
      // Görsel istekte ilk turdan generate_image zorla — model "ürettim" diye metin uydurmasın
      var apiText = _apiMessage(text, forceImage: wantImage);
      var attempt = 0;
      var rateWaitUsed = false;
      while (true) {
        attempt++;
        _silentAbort = false;
        bot.error = null;
        bot.status = null;
        final outcome = await _consumeChat(
          bot: bot,
          apiText: apiText,
          attachmentIds: ids,
          wantImage: wantImage,
        );
        final userStopped = _cancel?.isCompleted == true && !_silentAbort;
        if (userStopped) {
          if (bot.content.isEmpty && !bot.hasImageArtifact) bot.content = tx('_Durduruldu._');
          bot.generatingImage = false;
          break;
        }
        // 429: seçili modelde kal (ChatGPT); başka modele zıplama — bir kez bekle & dene
        if (outcome == _ChatOutcome.rateLimited) {
          if (!rateWaitUsed && !wantImage) {
            rateWaitUsed = true;
            const waitSec = 45;
            final label = currentProvider?.label ?? tx('ChatGPT');
            for (var s = waitSec; s > 0; s--) {
              if (_cancel?.isCompleted == true && !_silentAbort) break;
              bot
                ..error = null
                ..status = tx('{0} yoğun, {1} sn sonra tekrar…', [label, s]);
              notifyListeners();
              await Future<void>.delayed(const Duration(seconds: 1));
            }
            if (_cancel?.isCompleted == true && !_silentAbort) break;
            bot
              ..content = ''
              ..error = null
              ..status = tx('{0} tekrar deneniyor…', [label])
              ..generatingImage = false;
            notifyListeners();
            apiText = text;
            _cancel = Completer<void>();
            _silentAbort = false;
            continue;
          }
          bot.error ??= tx('ChatGPT kotası dolu. Biraz bekleyip tekrar dene.');
          bot.generatingImage = false;
          break;
        }
        // Görsel istendi ama dosya gelmedi (model "ürettim" yazmış olsa bile) → bir kez daha zorla
        if (wantImage &&
            attempt < 2 &&
            !bot.hasImageArtifact &&
            outcome != _ChatOutcome.rateLimited &&
            (outcome == _ChatOutcome.retryImage ||
                outcome == _ChatOutcome.ok ||
                outcome == _ChatOutcome.failed ||
                _looksLikeImageFailure(bot.content))) {
          bot
            ..content = ''
            ..error = null
            ..generatingImage = true
            ..artifacts = const [];
          notifyListeners();
          await Future<void>.delayed(const Duration(seconds: 1));
          if (_cancel?.isCompleted == true && !_silentAbort) break;
          apiText = _apiMessage(text, forceImage: true);
          _cancel = Completer<void>();
          _silentAbort = false;
          continue;
        }
        // Boş / sızmış yanıt: aynı modelde bir kez daha dene
        final emptyFail = bot.content.trim().isEmpty && !bot.hasImageArtifact;
        final bad = _looksLikeLeakedInstruction(bot.content) ||
            (emptyFail && (outcome == _ChatOutcome.ok || outcome == _ChatOutcome.failed));
        if (bad && attempt < 2 && !wantImage) {
          bot
            ..content = ''
            ..error = null
            ..generatingImage = false
            ..artifacts = const [];
          apiText = text;
          _cancel = Completer<void>();
          _silentAbort = false;
          notifyListeners();
          continue;
        }
        break;
      }
      if (_looksLikeLeakedInstruction(bot.content)) {
        bot.content = '';
        bot.error ??= tx('Yanıt alınamadı. Tekrar dene.');
      } else if (wantImage && !bot.hasImageArtifact) {
        // Sahte "görsel ürettim" metnini gösterme
        bot.content = '';
        bot.error ??= tx('Görsel oluşturulamadı. Tekrar dene.');
      } else if (bot.content.trim().isEmpty && !bot.hasImageArtifact) {
        bot.error ??= tx('Yanıt alınamadı. Tekrar dene.');
      }
      // Geçici hatalarda sohbet id'sini silme — geçmiş kaybolmasın
    } on ArconApiException catch (e) {
      bot.error = friendlyError(e.message);
      bot.generatingImage = false;
    } catch (e) {
      bot.error = friendlyError('$e');
      bot.generatingImage = false;
    } finally {
      bot
        ..streaming = false
        ..status = null
        ..generatingImage = false;
      sending = false;
      _cancel = null;
      notifyListeners();
    }
  }

  Future<_ChatOutcome> _consumeChat({
    required EngineMessage bot,
    required String apiText,
    required List<String> attachmentIds,
    required bool wantImage,
  }) async {
    var outcome = _ChatOutcome.ok;
    var gotDone = false;
    try {
      // Görsel üretimi OpenAI'da 2–4 dk; beklenmeyen generate_image için de pay bırak.
      final streamLimit = const Duration(minutes: 5);
      await for (final ev in engine
          .chat(
            conversationId: _conversationId!,
            message: apiText,
            provider: provider,
            attachmentIds: attachmentIds,
            cancel: _cancel!.future,
          )
          .timeout(streamLimit, onTimeout: (sink) {
        sink.addError(TimeoutException(bot.generatingImage || wantImage
            ? tx('Görsel üretimi zaman aşımına uğradı. Tekrar dene.')
            : tx('ARCON AI yanıt vermedi (zaman aşımı).')));
        sink.close();
      })) {
        switch (ev.type) {
          case 'meta':
            final id = ev.data['conversation_id'];
            if (id != null && '$id'.isNotEmpty) {
              _conversationId = '$id';
              _stashConversationFor(provider);
            }
          case 'progress' || 'tool_start' || 'tool_result' || 'image_start':
            if (ev.label.isNotEmpty) bot.status = ev.label;
            // Sunucu generate_image'a girdiyse (metinde "görsel" olmasa bile) animasyonu aç
            if (_eventLooksLikeImage(ev) || statusLooksLikeImage(bot.status)) {
              bot.generatingImage = true;
            }
            final prog = _progressOf(ev.data);
            if (prog != null) bot.imageProgress = prog;
            if (ev.data['artifacts'] is List || (ev.data['meta'] is Map && (ev.data['meta'] as Map)['artifacts'] != null)) {
              final meta = ev.data['meta'] is Map ? (ev.data['meta'] as Map).cast<String, dynamic>() : ev.data;
              bot.applyMeta(meta);
              if (bot.hasImageArtifact) {
                bot.generatingImage = false;
                bot.imageProgress = 1;
              }
            }
          case 'token':
            // Görsel üretilirken status'u silme — kart kalsın
            if (!bot.generatingImage) bot.status = null;
            bot.content += ev.text;
            if (!bot.generatingImage && !wantImage && !bot.hasImageArtifact && bot.content.trim().length > 80) {
              bot.generatingImage = false;
            }
          case 'done':
            gotDone = true;
            final content = '${ev.data['content'] ?? ''}';
            if (content.isNotEmpty) bot.content = content;
            bot.applyMeta(ev.data);
            if (bot.hasImageArtifact) {
              bot.generatingImage = false;
              bot.imageProgress = 1;
              // Görsel geldiyse açıklama gösterme
              bot.content = '';
            } else if (wantImage && _looksLikeImageFailure(bot.content)) {
              outcome = _ChatOutcome.retryImage;
              bot.generatingImage = true;
            } else if (bot.generatingImage && bot.content.trim().isNotEmpty) {
              bot.generatingImage = false;
            }
            final conv = ev.data['conversation'];
            if (conv is Map && conv['title'] != null) title = '${conv['title']}';
          case 'error':
            gotDone = true;
            final raw = '${ev.data['error'] ?? 'Cevap üretilemedi.'}';
            if (_isRateLimit(raw)) {
              outcome = _ChatOutcome.rateLimited;
              bot.error = friendlyError(raw);
              if (wantImage) bot.generatingImage = true;
            } else {
              bot.error = friendlyError(raw);
              outcome = _ChatOutcome.failed;
              bot.generatingImage = false;
            }
        }
        notifyListeners();
      }
    } on TimeoutException {
      outcome = _ChatOutcome.failed;
      if (bot.content.trim().isEmpty) {
        bot.error = tx('Yanıt zaman aşımına uğradı. Tekrar dene.');
      }
    } on ArconApiException catch (e) {
      outcome = _isRateLimit(e.message) ? _ChatOutcome.rateLimited : _ChatOutcome.failed;
      bot.error = friendlyError(e.message);
      bot.generatingImage = false;
    }
    // Akış bitti ama ne token ne done — sunucu sessiz kapandı
    if (!gotDone && bot.content.trim().isEmpty && bot.error == null && outcome == _ChatOutcome.ok) {
      outcome = _ChatOutcome.failed;
      bot.error = tx('Yanıt alınamadı. Tekrar dene.');
    }
    return outcome;
  }

  @override
  void dispose() {
    if (_cancel != null && !_cancel!.isCompleted) _cancel!.complete();
    super.dispose();
  }
}

enum _ChatOutcome { ok, failed, rateLimited, retryImage }
