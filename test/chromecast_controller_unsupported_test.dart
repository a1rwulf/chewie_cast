@TestOn('vm')
library;

import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/chromecast/chromecast_controller_unsupported.dart';
import 'package:flutter_test/flutter_test.dart';

/// The stub the barrel resolves to where `dart:io` is missing, i.e. web.
///
/// It exists so a cross-platform app can construct a ChromecastController
/// unconditionally, so what matters is that every member is safe to call and
/// reports "nothing here" rather than throwing.
void main() {
  late ChromecastController controller;

  setUp(() => controller = ChromecastController());
  tearDown(() => controller.dispose());

  test('reports itself as unsupported', () {
    expect(ChromecastController.isSupported, isFalse);
  });

  test('reports an inert state', () {
    expect(controller.devices, isEmpty);
    expect(controller.isDiscovering, isFalse);
    expect(controller.connectionState, CastConnectionState.disconnected);
    expect(controller.connectedDevice, isNull);
    expect(controller.errorDescription, isNull);
    expect(controller.value.isInitialized, isFalse);
    expect(controller.currentMedia, isNull);
  });

  test('every call is a safe no-op', () async {
    // An app on web still wires Chewie up to this; none of it may throw.
    await expectLater(controller.initialize(), completes);
    await expectLater(controller.startDiscovery(), completes);
    await expectLater(controller.stopDiscovery(), completes);
    await expectLater(
      controller.connect(const CastDevice(id: 'x', name: 'X')),
      completes,
    );
    await expectLater(controller.disconnect(), completes);
    await expectLater(
      controller.load(const CastMedia(url: 'https://example.com/v.mp4')),
      completes,
    );
    await expectLater(controller.play(), completes);
    await expectLater(controller.pause(), completes);
    await expectLater(controller.seekTo(Duration.zero), completes);
    await expectLater(controller.setVolume(0.5), completes);
    await expectLater(controller.setPlaybackSpeed(2), completes);

    expect(controller.connectionState, CastConnectionState.disconnected);
  });
}
