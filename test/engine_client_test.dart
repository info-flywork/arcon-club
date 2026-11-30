import 'dart:convert';

import 'package:arcon_club/arcon_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json', ...headers});

void main() {
  test('Bearer ile /api/v1/ai.php conversations çağırır (engine SSO yok)', () async {
    final seen = <http.BaseRequest>[];
    final engine = EngineClient(
      arcon: ArconApi(
        baseUrl: 'https://arconai.net/app/',
        appKey: 'club',
        token: 'arc_t_token_1234567890',
        client: MockClient((req) async => _json({'ok': true})),
      ),
      client: MockClient((req) async {
        seen.add(req);
        expect(req.url.path, contains('api/v1/ai.php'));
        expect(req.url.queryParameters['action'], 'conversations');
        expect(req.headers['Authorization'], 'Bearer arc_t_token_1234567890');
        return _json({
          'ok': true,
          'conversations': [
            {'id': 'abc123', 'title': 'Rapor', 'updated_at': '2026-10-20 10:00:00'},
          ],
        });
      }),
    );
    final list = await engine.conversations();
    expect(list.single.id, 'abc123');
    expect(list.single.title, 'Rapor');
    expect(seen, isNotEmpty);
  });

  test('new_chatbot text olayını token olayına çevirir', () {
    final ev = EngineClient.normalizeEvent({'type': 'text', 'text': 'Merhaba'});
    expect(ev.type, 'token');
    expect(ev.text, 'Merhaba');
    final done = EngineClient.normalizeEvent({
      'type': 'done',
      'display': {'text': 'Selam!'},
    });
    expect(done.type, 'done');
    expect(done.data['content'], 'Selam!');
  });
}
