import 'dart:async';

import 'package:chewie_cast/src/chromecast/cast_platform.dart';
import 'package:flutter_chrome_cast/_discovery_manager/discovery_manager_platform_interface.dart';
import 'package:flutter_chrome_cast/_remote_media_client/remote_media_client_platform.dart';
import 'package:flutter_chrome_cast/_session_manager/cast_session_manager_platform.dart';
import 'package:flutter_chrome_cast/entities/cast_device.dart';
import 'package:flutter_chrome_cast/entities/cast_media_status.dart';
import 'package:flutter_chrome_cast/entities/cast_options.dart';
import 'package:flutter_chrome_cast/entities/cast_session.dart';
import 'package:flutter_chrome_cast/enums/connection_state.dart';
import 'package:flutter_chrome_cast/entities/media_information.dart';
import 'package:flutter_chrome_cast/entities/media_seek_option.dart';

/// A Cast SDK that never touches a device.
///
/// Only the members [ChromecastController] actually calls are implemented; the
/// platform interfaces are wide, and `noSuchMethod` keeps the rest out of the
/// way rather than pinning this to every future addition upstream makes.
class FakeCastPlatform implements CastPlatform {
  FakeCastPlatform({
    this.isSupported = true,
    this.isAndroid = false,
    this.initializeFails = false,
  });

  @override
  final bool isSupported;

  @override
  final bool isAndroid;

  /// Makes `setSharedInstanceWithOptions` throw, as a failed SDK boot does.
  bool initializeFails;

  GoogleCastOptions? optionsUsed;
  int initializeCount = 0;

  @override
  final FakeDiscoveryManager discovery = FakeDiscoveryManager();

  @override
  final FakeSessionManager sessions = FakeSessionManager();

  @override
  final FakeRemoteMediaClient media = FakeRemoteMediaClient();

  @override
  Future<bool> setSharedInstanceWithOptions(GoogleCastOptions options) async {
    initializeCount++;
    optionsUsed = options;
    if (initializeFails) throw StateError('cast sdk unavailable');
    return true;
  }

  void dispose() {
    discovery.dispose();
    sessions.dispose();
    media.dispose();
  }
}

class FakeDiscoveryManager
    implements GoogleCastDiscoveryManagerPlatformInterface {
  final _devices = StreamController<List<GoogleCastDevice>>.broadcast();

  int startCount = 0;
  int stopCount = 0;
  Object? startError;
  Object? stopError;

  void emitDevices(List<GoogleCastDevice> devices) => _devices.add(devices);

  @override
  Stream<List<GoogleCastDevice>> get devicesStream => _devices.stream;

  @override
  Future<void> startDiscovery() async {
    startCount++;
    if (startError != null) throw startError!;
  }

  @override
  Future<void> stopDiscovery() async {
    stopCount++;
    if (stopError != null) throw stopError!;
  }

  void dispose() => _devices.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSessionManager implements GoogleCastSessionManagerPlatformInterface {
  final _sessions = StreamController<GoogleCastSession?>.broadcast();

  bool startSucceeds = true;
  Object? startError;

  /// When set, startSessionWithDevice waits on this, so a test can observe the
  /// controller mid-connect.
  Completer<bool>? startGate;
  Object? endError;
  GoogleCastDevice? startedWith;
  int endCount = 0;
  double? volumeSet;

  void emitSession(GoogleCastSession? session) => _sessions.add(session);

  @override
  Stream<GoogleCastSession?> get currentSessionStream => _sessions.stream;

  @override
  Future<bool> startSessionWithDevice(GoogleCastDevice device) async {
    startedWith = device;
    if (startError != null) throw startError!;
    final gate = startGate;
    if (gate != null) return gate.future;
    return startSucceeds;
  }

  @override
  Future<bool> endSession() async {
    endCount++;
    if (endError != null) throw endError!;
    return true;
  }

  @override
  void setDeviceVolume(double value) => volumeSet = value;

  void dispose() => _sessions.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeRemoteMediaClient
    implements GoogleCastRemoteMediaClientPlatformInterface {
  final _status = StreamController<GoggleCastMediaStatus?>.broadcast();
  final _position = StreamController<Duration>.broadcast();

  final List<String> calls = [];
  GoogleCastMediaInformation? loaded;
  bool? loadedAutoPlay;
  Duration? loadedAt;
  Object? loadError;
  Object? transportError;
  double? rateSet;
  Duration? seekedTo;

  void emitStatus(GoggleCastMediaStatus? status) => _status.add(status);
  void emitPosition(Duration position) => _position.add(position);

  @override
  Stream<GoggleCastMediaStatus?> get mediaStatusStream => _status.stream;

  @override
  Stream<Duration> get playerPositionStream => _position.stream;

  @override
  Future<void> loadMedia(
    GoogleCastMediaInformation mediaInfo, {
    bool autoPlay = true,
    Duration playPosition = Duration.zero,
    double playbackRate = 1.0,
    List<int>? activeTrackIds,
    String? credentials,
    String? credentialsType,
    Map<String, dynamic>? customData,
  }) async {
    calls.add('load');
    loaded = mediaInfo;
    loadedAutoPlay = autoPlay;
    loadedAt = playPosition;
    if (loadError != null) throw loadError!;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    if (transportError != null) throw transportError!;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (transportError != null) throw transportError!;
  }

  @override
  Future<void> seek(GoogleCastMediaSeekOption option) async {
    calls.add('seek');
    seekedTo = option.position;
    if (transportError != null) throw transportError!;
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    calls.add('rate');
    rateSet = rate;
    if (transportError != null) throw transportError!;
  }

  void dispose() {
    _status.close();
    _position.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [GoogleCastSession] is abstract, so tests need a concrete one.
class FakeSession implements GoogleCastSession {
  FakeSession({
    required this.connectionState,
    this.device,
    this.currentDeviceVolume = 1.0,
    this.currentDeviceMuted = false,
    this.sessionID = 's1',
    this.deviceStatusText = '',
  });

  @override
  final GoogleCastConnectState connectionState;
  @override
  final GoogleCastDevice? device;
  @override
  final double currentDeviceVolume;
  @override
  final bool currentDeviceMuted;
  @override
  final String? sessionID;
  @override
  final String deviceStatusText;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
