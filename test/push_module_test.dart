import 'package:arcon_club/src/push/push_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => PushService.onOpenModule = null);

  test('modül bildirimi modül anahtarını verir', () {
    expect(PushService.moduleOf({'type': 'module', 'module': 'asistan'}), 'asistan');
    expect(PushService.moduleOf({'type': 'talk', 'module': 'asistan'}), isNull);
    expect(PushService.moduleOf({'type': 'module'}), isNull);
    expect(PushService.moduleOf({'type': 'module', 'module': '../x'}), isNull);
  });

  test('yerel bildirime dokunma modülü açar, sohbeti açmaz', () {
    final opened = <String>[];
    PushService.onOpenModule = opened.add;
    PushService.openTalkChannel.value = null;
    PushService.handleNotificationPayload('module:asistan');
    PushService.handleNotificationPayload('module:');
    PushService.handleNotificationPayload(null);
    expect(opened, ['asistan']);
    expect(PushService.openTalkChannel.value, isNull);
    PushService.handleNotificationPayload('42');
    expect(PushService.openTalkChannel.value, 42);
    expect(opened, ['asistan']);
  });
}
