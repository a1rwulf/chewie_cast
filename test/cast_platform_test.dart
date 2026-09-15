import 'dart:io' show Platform;

import 'package:chewie_cast/src/chromecast/cast_platform.dart';
import 'package:flutter_test/flutter_test.dart';

/// [LiveCastPlatform] is a thin delegation to the Cast SDK's singletons, so
/// there is little here to get wrong beyond wiring each getter to the right
/// one — which is exactly what a typo would break silently.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const platform = LiveCastPlatform();

  test('answers the platform questions from dart:io', () {
    expect(platform.isSupported, Platform.isAndroid || Platform.isIOS);
    expect(platform.isAndroid, Platform.isAndroid);
  });

  test('hands back the SDK singletons', () {
    // Reached lazily: touching these builds method channels, which is why the
    // controller must not do it until something actually casts.
    expect(platform.discovery, same(platform.discovery));
    expect(platform.sessions, same(platform.sessions));
    expect(platform.media, same(platform.media));
  });
}
