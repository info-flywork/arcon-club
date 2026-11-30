import 'package:arcon_club/src/ui/club_deep_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('arconclub://open/people → people', () {
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://open/people')), 'people');
  });

  test('arconclub://module/mag → mag', () {
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://module/mag')), 'mag');
  });

  test('arconclub://ai_hub → ai_hub', () {
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://ai_hub')), 'ai_hub');
  });

  test('auth host ignored', () {
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://auth?code=x')), isNull);
  });

  test('aliases normalize', () {
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://open/academy')), 'akademi');
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://open/score')), 'skor');
    expect(ClubDeepLink.moduleKeyFromUri(Uri.parse('arconclub://open/to-do')), 'todo');
  });
}
