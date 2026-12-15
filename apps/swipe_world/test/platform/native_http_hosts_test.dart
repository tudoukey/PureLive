import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_world/platform/native_http.dart';

void main() {
  test('only Twitch GraphQL uses Android native TLS', () {
    expect(AndroidNativeHttp.allows(Uri.parse('https://gql.twitch.tv/gql')), isTrue);
    expect(AndroidNativeHttp.allows(Uri.parse('http://gql.twitch.tv/gql')), isFalse);
    expect(AndroidNativeHttp.allows(Uri.parse('https://example.com/')), isFalse);
  });
}
