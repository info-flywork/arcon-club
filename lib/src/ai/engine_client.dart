import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import 'engine_models.dart';
import '../i18n/i18n.dart';

/// ARCON AI istemcisi — `arcon-ai-last-version` mobil API (`/api/v1/ai`) + new_chatbot.
/// Ayrı arcon-ai-engine SSO yok; Bearer token ile aynı sunucuya gider.
class EngineClient {
  EngineClient({required this.arcon, http.Client? client}) : _http = client ?? http.Client();

  final ArconApi arcon;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);

  bool get isConnected => arcon.token != null && arcon.token!.isNotEmpty;

  Map<String, String> get authHeaders => {
        'Accept': 'application/json',
        if (arcon.token != null && arcon.token!.isNotEmpty) 'Authorization': 'Bearer ${arcon.token}',
      };

  Uri _ai([Map<String, String>? query]) {
    final base = Uri.parse(arcon.baseUrl);
    return base.resolve('api/v1/ai.php').replace(queryParameters: query == null || query.isEmpty ? null : query);
  }

  /// Görsel/dosya indirmek için (Image.network headers).
  // ignore: unnecessary_getters_setters
  Map<String, String> get downloadHeaders => authHeaders;

  Uri artifactUrl(EngineArtifact a, String conversationId) =>
      Uri.parse(arcon.baseUrl).resolve('new_chatbot/file.php').replace(queryParameters: {
        'id': '${a.id}',
        'conversation_id': conversationId,
      });

  Future<void> connect() async {
    if (!isConnected) {
      throw ArconApiException('engine_auth', tx('Oturum yok. Yeniden giriş yap.'));
    }
  }

  Future<void> _ensure() async {
    if (!isConnected) await connect();
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } on FormatException {
      throw ArconApiException('bad_response', tx('ARCON AI beklenmeyen bir yanıt verdi.'), status: res.statusCode);
    }
    if (res.statusCode >= 400 || body['ok'] == false || body['success'] == false) {
      final e = body['error'];
      final msg = e is Map ? '${e['message'] ?? 'İşlem tamamlanamadı.'}' : '${e ?? 'İşlem tamamlanamadı.'}';
      throw ArconApiException(e is Map ? '${e['code'] ?? 'error'}' : 'error', msg, status: res.statusCode);
    }
    return body;
  }

  Future<Map<String, dynamic>> _call(Future<http.Response> Function() send) async {
    await _ensure();
    try {
      final res = await send().timeout(_timeout);
      return _decode(res);
    } on ArconApiException {
      rethrow;
    } on Exception {
      throw ArconApiException('network', tx('ARCON AI\'ya ulaşılamadı. Bağlantınızı kontrol edin.'));
    }
  }

  Map<String, String> get _json => {'Content-Type': 'application/json', ...authHeaders};

  Future<Map<String, dynamic>> _get(String action, [Map<String, String>? q]) => _call(
        () => _http.get(_ai({'action': action, ...?q}), headers: _json),
      );

  Future<Map<String, dynamic>> _post(String action, [Object? body]) => _call(() {
        final r = http.Request('POST', _ai({'action': action}))
          ..headers.addAll(_json)
          ..body = jsonEncode(body ?? {});
        return _http.send(r).then(http.Response.fromStream);
      });

  Future<List<EngineProvider>> providers() async =>
      ((await _get('providers'))['providers'] as List).cast<Map<String, dynamic>>().map(EngineProvider.fromJson).toList();

  Future<List<EngineConversation>> conversations({String? projectId, bool archived = false}) async {
    final j = await _get('conversations');
    return (j['conversations'] as List).cast<Map<String, dynamic>>().map(EngineConversation.fromJson).toList();
  }

  Future<List<EngineConversation>> search(String q) async {
    final j = await _get('search', {'q': q});
    return ((j['results'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map((r) => EngineConversation.fromJson({...r, 'id': r['conversation_id'] ?? r['id'], 'title': r['title']}))
        .toList();
  }

  Future<EngineConversation> createConversation({String title = 'Yeni sohbet', String? projectId}) async =>
      EngineConversation.fromJson(
          (await _post('conversation_create', {'title': title, if (projectId != null) 'project_id': projectId}))['conversation']
              as Map<String, dynamic>);

  Future<(EngineConversation, List<EngineMessage>)> conversation(String id) async {
    final j = await _get('conversation', {'id': id});
    return (
      EngineConversation.fromJson(j['conversation'] as Map<String, dynamic>),
      (j['messages'] as List).cast<Map<String, dynamic>>().map(EngineMessage.fromJson).toList(),
    );
  }

  Future<void> rename(String id, String title) => _post('rename', {'id': id, 'title': title});
  Future<void> archive(String id) async {} // new_chatbot'ta arşiv yok
  Future<void> restore(String id) async {}
  Future<void> deleteConversation(String id) => _post('delete', {'id': id});

  Future<List<EngineProject>> projects() async => const [];

  Future<EngineProject> createProject(String name, {String? description, String? instructions}) async =>
      throw ArconApiException('unsupported', tx('Projeler henüz mobilde yok.'));

  Future<List<EngineMemory>> memories() async => const [];
  Future<void> addMemory(String content) async {}
  Future<void> deleteMemory(int id) async {}

  Future<EngineFile> upload(String path, String filename) async {
    await _ensure();
    // new_chatbot upload — api.php?action=upload
    final uri = Uri.parse(arcon.baseUrl).resolve('new_chatbot/api.php').replace(queryParameters: {'action': 'upload'});
    final req = http.MultipartRequest('POST', uri)
      ..headers.addAll(authHeaders)
      ..files.add(await http.MultipartFile.fromPath('file', path, filename: filename));
    final res = await http.Response.fromStream(await _http.send(req)).timeout(_timeout);
    final j = _decode(res);
    final f = (j['file'] as Map?)?.cast<String, dynamic>() ?? const {};
    return EngineFile.fromJson({
      'id': f['id'] ?? 0,
      'original_name': f['original_name'] ?? f['name'] ?? filename,
      'mime_type': f['mime'] ?? f['mime_type'] ?? '',
      'size': f['size_bytes'] ?? f['size'] ?? 0,
    });
  }

  Future<List<int>> download(Uri u) async {
    await _ensure();
    final res = await _http.get(u, headers: authHeaders).timeout(const Duration(minutes: 2));
    if (res.statusCode != 200) {
      throw ArconApiException('download', tx('Dosya indirilemedi.'), status: res.statusCode);
    }
    return res.bodyBytes;
  }

  /// new_chatbot SSE olaylarını motor olaylarına çevirir (`text` → `token`, …).
  static EngineEvent normalizeEvent(Map<String, dynamic> j) {
    final type = '${j['type'] ?? ''}';
    switch (type) {
      case 'text':
        return EngineEvent('token', {...j, 'text': j['text'] ?? j['delta'] ?? ''});
      case 'status':
        return EngineEvent('progress', {...j, 'label': j['label'] ?? ''});
      case 'image_start':
        return EngineEvent('image_start', {
          ...j,
          'label': j['label'] ?? tx('Görsel oluşturuyor…'),
        });
      case 'done':
        final display = j['display'];
        final content = display is Map ? '${display['text'] ?? ''}' : '${j['content'] ?? ''}';
        final meta = <String, dynamic>{
          ...j,
          'content': content,
          if (display is Map) ...{
            'sources': display['sources'] ?? [],
            // Üretilen görseller display.images'ta (f_…); dosyalar display.files'ta
            'images': display['images'] ?? [],
            'files': display['files'] ?? [],
            'artifacts': [
              ...((display['files'] as List?) ?? const []),
              ...((display['images'] as List?) ?? const []),
            ],
          },
        };
        return EngineEvent('done', meta);
      case 'error':
        return EngineEvent('error', {'error': j['message'] ?? j['error'] ?? tx('Cevap üretilemedi.')});
      case 'title':
        return EngineEvent('done', {
          'conversation': {'title': j['title']},
          'content': '',
        });
      case 'image':
      case 'file':
        return EngineEvent('tool_result', {
          ...j,
          'artifacts': [
            {
              'id': '${j['id'] ?? j['file_id'] ?? ''}',
              'filename': j['filename'] ?? j['name'] ?? 'dosya',
              'mime_type': j['mime'] ?? j['mime_type'] ?? (type == 'image' ? 'image/png' : ''),
              'mime': j['mime'] ?? j['mime_type'] ?? (type == 'image' ? 'image/png' : ''),
              'type': type,
              'size': j['size'] ?? 0,
            }
          ],
        });
      default:
        return EngineEvent(type, j);
    }
  }

  /// Mesaj gönderir; cevap parça parça akar. [cancel] tamamlanınca bağlantı kesilir.
  Stream<EngineEvent> chat({
    required String conversationId,
    required String message,
    String provider = 'chatgpt',
    List<String> attachmentIds = const [],
    Future<void>? cancel,
  }) async* {
    await _ensure();
    final client = http.Client();
    var cancelled = false;
    unawaited(cancel?.then((_) {
      cancelled = true;
      client.close();
    }));
    try {
      Future<http.StreamedResponse> send() => client
          .send(http.Request('POST', _ai({'action': 'chat'}))
            ..headers.addAll({..._json, 'Accept': 'text/event-stream'})
            ..body = jsonEncode({
              'conversation_id': conversationId,
              'message': message,
              'text': message,
              'provider': provider,
              'mode': 'send',
              'attachments': [for (final id in attachmentIds) {'id': id}],
              'upload_ids': attachmentIds,
            }))
          .timeout(const Duration(seconds: 45), onTimeout: () {
            client.close();
            throw ArconApiException('timeout', tx('ARCON AI yanıt vermedi (bağlantı zaman aşımı).'));
          });
      var res = await send();
      final type = res.headers['content-type'] ?? '';
      if (res.statusCode != 200 || !type.contains('event-stream')) {
        _decode(await http.Response.fromStream(res));
        throw ArconApiException('bad_response', tx('ARCON AI yanıt veremedi.'));
      }
      var buf = '';
      await for (final chunk in res.stream.transform(utf8.decoder)) {
        if (cancelled) break;
        buf += chunk.replaceAll('\r\n', '\n');
        var cut = buf.indexOf('\n\n');
        while (cut >= 0) {
          final block = buf.substring(0, cut);
          buf = buf.substring(cut + 2);
          for (final line in block.split('\n')) {
            if (!line.startsWith('data:')) continue;
            try {
              final raw = jsonDecode(line.substring(5).trim()) as Map<String, dynamic>;
              final ev = normalizeEvent(raw);
              if (ev.type != 'ping') yield ev;
            } on FormatException {
              // yarım satır
            }
          }
          cut = buf.indexOf('\n\n');
        }
      }
    } on ArconApiException {
      rethrow;
    } on http.ClientException {
      if (!cancelled) {
        throw ArconApiException('network', tx('ARCON AI bağlantısı kesildi. Tekrar dene.'));
      }
    } on TimeoutException {
      throw ArconApiException('timeout', tx('ARCON AI yanıt vermedi (zaman aşımı).'));
    } finally {
      client.close();
    }
  }
}
