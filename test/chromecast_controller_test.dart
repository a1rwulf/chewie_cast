import 'dart:async';

import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/chromecast/chromecast_controller.dart';
import 'package:flutter_chrome_cast/entities/cast_device.dart';
import 'package:flutter_chrome_cast/entities/cast_media_status.dart';
import 'package:flutter_chrome_cast/entities/media_information.dart';
import 'package:flutter_chrome_cast/enums/connection_state.dart';
import 'package:flutter_chrome_cast/enums/idle_reason.dart';
import 'package:flutter_chrome_cast/enums/player_state.dart';
import 'package:flutter_chrome_cast/enums/repeat_mode.dart';
import 'package:flutter_chrome_cast/models/android/android_cast_options.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_cast_platform.dart';

GoogleCastDevice _device({String id = 'tv', String name = 'Living Room TV'}) {
  return GoogleCastDevice(
    deviceID: id,
    friendlyName: name,
    modelName: 'Chromecast Ultra',
    statusText: null,
    deviceVersion: '1.0',
    isOnLocalNetwork: true,
    category: 'cast',
    uniqueID: id,
  );
}

FakeSession _session({
  required GoogleCastConnectState state,
  GoogleCastDevice? device,
  double volume = 1.0,
  bool muted = false,
}) {
  return FakeSession(
    connectionState: state,
    device: device,
    currentDeviceMuted: muted,
    currentDeviceVolume: volume,
  );
}

GoggleCastMediaStatus _status({
  CastMediaPlayerState playerState = CastMediaPlayerState.playing,
  GoogleCastMediaIdleReason? idleReason,
  num volume = 1.0,
  bool isMuted = false,
}) {
  return GoggleCastMediaStatus(
    mediaSessionID: 1,
    playerState: playerState,
    idleReason: idleReason,
    playbackRate: 1.0,
    volume: volume,
    isMuted: isMuted,
    repeatMode: GoogleCastMediaRepeatMode.off,
    mediaInformation: GoogleCastMediaInformation(
      contentId: 'x',
      streamType: CastMediaStreamType.buffered,
      contentType: 'video/mp4',
      duration: const Duration(minutes: 5),
    ),
  );
}

const _media = CastMedia(url: 'https://example.com/v.m3u8', title: 'V');

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeCastPlatform platform;
  late ChromecastController controller;

  setUp(() {
    platform = FakeCastPlatform();
    controller = ChromecastController(platform: platform);
  });

  tearDown(() {
    controller.dispose();
    platform.dispose();
  });

  group('initialize', () {
    test('boots the SDK once however often it is called', () async {
      await controller.initialize();
      await controller.initialize();

      expect(platform.initializeCount, 1);
    });

    test('does nothing at all on an unsupported platform', () async {
      final inert = ChromecastController(
        platform: FakeCastPlatform(isSupported: false),
      );
      addTearDown(inert.dispose);

      await inert.initialize();
      await inert.startDiscovery();

      expect(inert.isDiscovering, isFalse);
      expect(inert.connectionState, CastConnectionState.disconnected);
    });

    test('reports a failed boot and stays uninitialized', () async {
      platform.initializeFails = true;

      await controller.initialize();

      expect(controller.errorDescription, contains('Could not initialize'));
    });

    test('picks the options its platform wants', () async {
      final android = FakeCastPlatform(isAndroid: true);
      final onAndroid = ChromecastController(
        platform: android,
        receiverApplicationId: 'ABCD1234',
      );
      addTearDown(onAndroid.dispose);

      await onAndroid.initialize();

      expect(android.optionsUsed, isA<GoogleCastOptionsAndroid>());
    });
  });

  group('discovery', () {
    test('starts, and reports devices as they are found', () async {
      await controller.startDiscovery();

      expect(platform.discovery.startCount, 1);
      expect(controller.isDiscovering, isTrue);

      platform.discovery.emitDevices([_device(), _device(id: 'k', name: 'K')]);
      await _tick();

      expect(controller.devices.map((d) => d.name), ['Living Room TV', 'K']);
    });

    test('does not start when the SDK failed to boot', () async {
      platform.initializeFails = true;

      await controller.startDiscovery();

      // Running anyway would call into an unconfigured GCKCastContext, which
      // raises natively on iOS rather than returning an error.
      expect(platform.discovery.startCount, 0);
      expect(controller.isDiscovering, isFalse);
    });

    test('reports a failure to start', () async {
      platform.discovery.startError = StateError('nope');

      await controller.startDiscovery();

      expect(controller.errorDescription, contains('Could not start'));
      expect(controller.isDiscovering, isFalse);
    });

    test('stops, and stops being discovering even if the SDK throws', () async {
      await controller.startDiscovery();
      platform.discovery.stopError = StateError('nope');

      await controller.stopDiscovery();

      expect(platform.discovery.stopCount, 1);
      expect(controller.isDiscovering, isFalse);
      expect(controller.errorDescription, contains('Could not stop'));
    });

    test('stopping before initialize does nothing', () async {
      await controller.stopDiscovery();

      expect(platform.discovery.stopCount, 0);
    });

    test('disposing stops discovery rather than leaving it scanning', () async {
      final ownPlatform = FakeCastPlatform();
      final own = ChromecastController(platform: ownPlatform);
      addTearDown(ownPlatform.dispose);
      await own.startDiscovery();

      own.dispose();
      await _tick();

      // Otherwise discovery keeps the radio busy for the life of the process.
      expect(ownPlatform.discovery.stopCount, 1);
    });
  });

  group('connect', () {
    test('reports connecting immediately, before the SDK confirms', () async {
      await controller.startDiscovery();
      platform.discovery.emitDevices([_device()]);
      await _tick();

      final gate = Completer<bool>();
      platform.sessions.startGate = gate;

      final future = controller.connect(controller.devices.single);
      await _tick();

      // Chewie has nothing to name in its "connecting to…" UI until this is
      // set, and the SDK's own state arrives over the session stream later.
      expect(controller.connectionState, CastConnectionState.connecting);
      expect(controller.connectedDevice?.name, 'Living Room TV');

      gate.complete(true);
      await future;
    });

    test('refuses a device that has left the network', () async {
      await controller.initialize();

      await controller.connect(const CastDevice(id: 'ghost', name: 'Ghost TV'));

      expect(controller.errorDescription, contains('no longer on the network'));
      expect(controller.connectionState, CastConnectionState.disconnected);
    });

    test('rolls back when the session will not start', () async {
      await controller.startDiscovery();
      platform.discovery.emitDevices([_device()]);
      await _tick();
      platform.sessions.startSucceeds = false;

      await controller.connect(controller.devices.single);

      expect(controller.connectedDevice, isNull);
      expect(controller.connectionState, CastConnectionState.disconnected);
      expect(
        controller.errorDescription,
        contains('Could not start a session'),
      );
    });

    test('rolls back when starting the session throws', () async {
      await controller.startDiscovery();
      platform.discovery.emitDevices([_device()]);
      await _tick();
      platform.sessions.startError = StateError('boom');

      await controller.connect(controller.devices.single);

      expect(controller.connectedDevice, isNull);
      expect(controller.errorDescription, contains('Could not connect'));
    });
  });

  group('disconnect', () {
    test('ends the session', () async {
      await controller.initialize();

      await controller.disconnect();

      expect(platform.sessions.endCount, 1);
    });

    test('still reports disconnected when ending throws', () async {
      await controller.initialize();
      platform.sessions.endError = StateError('boom');

      await controller.disconnect();

      // Chewie waits on `disconnected` to take playback back; without it the
      // user is stranded on a casting overlay with a dead session.
      expect(controller.connectionState, CastConnectionState.disconnected);
      expect(controller.connectedDevice, isNull);
    });
  });

  group('session events', () {
    test('adopts the device the session reports', () async {
      await controller.initialize();

      platform.sessions.emitSession(
        _session(state: GoogleCastConnectState.connected, device: _device()),
      );
      await _tick();

      expect(controller.connectionState, CastConnectionState.connected);
      expect(controller.connectedDevice?.name, 'Living Room TV');
    });

    test(
      'clears state on a disconnected session that still names a device',
      () async {
        await controller.initialize();
        platform.sessions.emitSession(
          _session(state: GoogleCastConnectState.connected, device: _device()),
        );
        await _tick();
        await controller.load(_media);

        // What the SDK actually sends after onSessionStartFailed, and on
        // Android when onSessionEnded fires while currentCastSession is set.
        platform.sessions.emitSession(
          _session(
            state: GoogleCastConnectState.disconnected,
            device: _device(),
          ),
        );
        await _tick();

        // Left stale, the picker renders that TV as current and refuses to
        // reconnect to it, and the next handover skips load() entirely.
        expect(controller.connectedDevice, isNull);
        expect(controller.currentMedia, isNull);
        expect(controller.value.isInitialized, isFalse);
      },
    );

    test('a null session disconnects', () async {
      await controller.initialize();
      platform.sessions.emitSession(
        _session(state: GoogleCastConnectState.connected, device: _device()),
      );
      await _tick();

      platform.sessions.emitSession(null);
      await _tick();

      expect(controller.connectionState, CastConnectionState.disconnected);
      expect(controller.connectedDevice, isNull);
    });
  });

  group('playback', () {
    setUp(() async {
      await controller.initialize();
    });

    test('load hands the media to the receiver', () async {
      await controller.load(_media, startAt: const Duration(seconds: 30));

      expect(platform.media.loaded?.contentId, _media.url);
      expect(platform.media.loadedAt, const Duration(seconds: 30));
      expect(controller.currentMedia, _media);
    });

    test('load reports a receiver that refuses the media', () async {
      platform.media.loadError = StateError('bad media');

      await controller.load(_media);

      expect(controller.errorDescription, contains('would not play'));
    });

    test('play resumes when the receiver merely paused', () async {
      platform.media.emitStatus(
        _status(playerState: CastMediaPlayerState.paused),
      );
      await _tick();

      await controller.play();

      expect(platform.media.calls, contains('play'));
      expect(platform.media.calls, isNot(contains('load')));
    });

    test('play restarts the item the receiver finished', () async {
      await controller.load(_media);
      platform.media.calls.clear();
      platform.media.emitStatus(
        _status(
          playerState: CastMediaPlayerState.idle,
          idleReason: GoogleCastMediaIdleReason.finished,
        ),
      );
      await _tick();

      await controller.play();

      expect(platform.media.calls, contains('load'));
      expect(platform.media.loadedAt, Duration.zero);
    });

    test('play resumes in place when the receiver was interrupted', () async {
      await controller.load(_media);
      platform.media.calls.clear();
      platform.media.emitPosition(const Duration(minutes: 2));
      platform.media.emitStatus(
        _status(
          playerState: CastMediaPlayerState.idle,
          idleReason: GoogleCastMediaIdleReason.interrupted,
        ),
      );
      await _tick();

      await controller.play();

      // Restarting a film from zero because of a hiccup loses the viewer's
      // place, which is what treating any idle state as "finished" did.
      expect(platform.media.calls, isNot(contains('load')));
      expect(platform.media.calls, contains('play'));
    });

    test('play before any status resumes at the last position', () async {
      await controller.load(_media);
      platform.media.calls.clear();
      platform.media.emitPosition(const Duration(minutes: 1));
      await _tick();

      await controller.play();

      expect(platform.media.loadedAt, const Duration(minutes: 1));
    });

    test('pause, seek and playback speed reach the receiver', () async {
      await controller.pause();
      await controller.seekTo(const Duration(seconds: 90));
      await controller.setPlaybackSpeed(1.5);

      expect(platform.media.calls, containsAll(['pause', 'seek', 'rate']));
      expect(platform.media.seekedTo, const Duration(seconds: 90));
      expect(platform.media.rateSet, 1.5);
    });

    test('a transport failure is reported', () async {
      platform.media.transportError = StateError('boom');

      await controller.pause();

      expect(controller.errorDescription, contains('Could not pause'));
    });

    test('volume is clamped and sent to the device', () async {
      await controller.setVolume(1.7);
      expect(platform.sessions.volumeSet, 1.0);

      await controller.setVolume(-2);
      expect(platform.sessions.volumeSet, 0.0);
    });

    test('position updates flow into the player value', () async {
      platform.media.emitStatus(_status());
      platform.media.emitPosition(const Duration(seconds: 42));
      await _tick();

      expect(controller.value.position, const Duration(seconds: 42));
      expect(controller.value.isPlaying, isTrue);
    });
  });

  group('volume reporting', () {
    test('prefers the device volume over the stream volume', () async {
      await controller.initialize();

      platform.sessions.emitSession(
        _session(
          state: GoogleCastConnectState.connected,
          device: _device(),
          volume: 0.3,
        ),
      );
      await _tick();
      // The status carries the *stream* volume, which is a different number on
      // iOS and would snap a just-dragged slider back.
      platform.media.emitStatus(_status(volume: 0.9));
      await _tick();

      expect(controller.value.volume, 0.3);
    });

    test('a muted receiver reports zero', () async {
      await controller.initialize();

      platform.sessions.emitSession(
        _session(
          state: GoogleCastConnectState.connected,
          device: _device(),
          volume: 0.8,
          muted: true,
        ),
      );
      platform.media.emitStatus(_status(volume: 0.9));
      await _tick();

      expect(controller.value.volume, 0.0);
    });
  });

  group('errorDescription', () {
    test('is cleared by the next successful operation', () async {
      platform.discovery.startError = StateError('nope');
      await controller.startDiscovery();
      expect(controller.errorDescription, isNotNull);

      platform.discovery.startError = null;
      await controller.startDiscovery();

      // The contract says it is cleared on the next success; leaving it pinned
      // shows a stale error through every later session.
      expect(controller.errorDescription, isNull);
    });

    test('is cleared by a successful transport call', () async {
      await controller.initialize();
      platform.media.transportError = StateError('boom');
      await controller.pause();
      expect(controller.errorDescription, isNotNull);

      platform.media.transportError = null;
      await controller.pause();

      expect(controller.errorDescription, isNull);
    });
  });
}
