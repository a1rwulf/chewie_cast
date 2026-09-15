import 'dart:async';

import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/chromecast/cast_platform.dart';
import 'package:chewie_cast/src/chromecast/mappers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/entities/cast_device.dart';
import 'package:flutter_chrome_cast/entities/cast_media_status.dart';
import 'package:flutter_chrome_cast/entities/cast_options.dart';
import 'package:flutter_chrome_cast/entities/cast_session.dart';
import 'package:flutter_chrome_cast/entities/discovery_criteria.dart';
import 'package:flutter_chrome_cast/entities/media_seek_option.dart';
import 'package:flutter_chrome_cast/enums/idle_reason.dart';
import 'package:flutter_chrome_cast/enums/player_state.dart';
import 'package:flutter_chrome_cast/models/android/android_cast_options.dart';
import 'package:flutter_chrome_cast/models/ios/ios_cast_options.dart';
import 'package:video_player/video_player.dart';

/// Google's sample Media Receiver — the styled default app that plays plain
/// media without you registering anything with Google.
const String kDefaultReceiverApplicationId = 'CC1AD845';

/// A [ChewieCastController] backed by the Google Cast SDK.
///
/// Hand one to `ChewieController.castController` and Chewie grows a cast
/// button, a device picker, and the handover between the phone and the TV:
///
/// ```dart
/// final cast = ChromecastController();
/// await cast.initialize();
///
/// ChewieController(
///   videoPlayerController: videoPlayerController,
///   castController: cast,
///   castMedia: CastMedia(url: 'https://example.com/video.mp4'),
/// );
/// ```
///
/// The app owns this object: create it once, keep it for as long as casting
/// should be possible, and [dispose] it yourself. Chewie only listens.
///
/// Android and iOS only. On every other platform it reports [isSupported] as
/// false and stays inert, so an app that also builds for web or desktop can
/// construct it unconditionally — see the note on web in the README.
class ChromecastController extends ChewieCastController {
  ChromecastController({
    this.receiverApplicationId = kDefaultReceiverApplicationId,
    @visibleForTesting CastPlatform? platform,
  }) : _platform = platform ?? const LiveCastPlatform();

  /// The Cast SDK. Injectable so this controller can be exercised off a phone;
  /// see [CastPlatform].
  final CastPlatform _platform;

  /// The receiver app to cast to. Defaults to Google's Media Receiver, which
  /// plays ordinary streams without registration; replace it with your own
  /// registered application ID for custom receiver behaviour such as DRM or
  /// authenticated fetches.
  final String receiverApplicationId;

  /// Whether the Cast SDK exists on this platform at all.
  /// Whether the Cast SDK exists on this platform at all.
  ///
  /// Static so an app can gate Chewie's cast button on it without building a
  /// controller: `allowCasting: ChromecastController.isSupported`.
  static bool get isSupported => const LiveCastPlatform().isSupported;

  /// The same question for this instance, which a test can answer differently.
  bool get _isSupported => _platform.isSupported;

  final List<CastDevice> _devices = [];
  final Map<String, GoogleCastDevice> _devicesById = {};

  CastConnectionState _connectionState = CastConnectionState.disconnected;
  CastDevice? _connectedDevice;
  bool _isDiscovering = false;
  String? _errorDescription;
  VideoPlayerValue _value = const VideoPlayerValue.uninitialized();

  GoggleCastMediaStatus? _mediaStatus;

  /// The receiver's own volume, which is what setVolume writes.
  double? _deviceVolume;
  Duration _position = Duration.zero;

  /// The last media handed to the receiver.
  ///
  /// Kept so playback can be restarted after the receiver finishes an item: at
  /// that point the media session is gone and there is nothing left to resume.
  CastMedia? _lastMedia;

  StreamSubscription<List<GoogleCastDevice>>? _devicesSub;
  StreamSubscription<GoogleCastSession?>? _sessionSub;
  StreamSubscription<GoggleCastMediaStatus?>? _mediaStatusSub;
  StreamSubscription<Duration>? _positionSub;

  bool _initialized = false;
  bool _disposed = false;

  @override
  List<CastDevice> get devices => List.unmodifiable(_devices);

  @override
  bool get isDiscovering => _isDiscovering;

  @override
  CastConnectionState get connectionState => _connectionState;

  @override
  CastDevice? get connectedDevice => _connectedDevice;

  @override
  String? get errorDescription => _errorDescription;

  @override
  VideoPlayerValue get value => _value;

  @override
  CastMedia? get currentMedia => _lastMedia;

  /// Boots the Cast SDK and starts listening to it.
  ///
  /// Safe to call more than once; only the first call does anything. On an
  /// unsupported platform it returns without touching the plugin, leaving the
  /// controller inert rather than throwing.
  ///
  /// Calling it early — at app start rather than on the first cast button tap —
  /// means an already-running session from a previous launch is picked back up
  /// before the user goes looking for it.
  Future<void> initialize() async {
    if (_initialized || !_isSupported) return;
    _initialized = true;

    try {
      await _platform.setSharedInstanceWithOptions(_buildOptions());
    } catch (error) {
      _initialized = false;
      _fail('Could not initialize the Cast SDK: $error');
      return;
    }

    _devicesSub = _platform.discovery.devicesStream.listen(_onDevices);
    _sessionSub = _platform.sessions.currentSessionStream.listen(_onSession);
    _mediaStatusSub = _platform.media.mediaStatusStream.listen(_onMediaStatus);
    _positionSub = _platform.media.playerPositionStream.listen(_onPosition);
  }

  GoogleCastOptions _buildOptions() {
    if (_platform.isAndroid) {
      return GoogleCastOptionsAndroid(appId: receiverApplicationId);
    }
    return IOSGoogleCastOptions(
      GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(
        receiverApplicationId,
      ),
    );
  }

  @override
  Future<void> startDiscovery() async {
    // Chewie calls this when the picker opens, which for an app that never
    // called initialize() is the first moment casting matters.
    await initialize();
    // initialize() resets this when the SDK could not be set up; without the
    // guard discovery runs against a Cast context that was never configured,
    // which raises natively on iOS rather than returning a Flutter error.
    if (!_isSupported || !_initialized) return;

    try {
      await _platform.discovery.startDiscovery();
      _errorDescription = null;
      _isDiscovering = true;
      _notify();
    } catch (error) {
      _fail('Could not start discovery: $error');
    }
  }

  @override
  Future<void> stopDiscovery() async {
    if (!_isSupported || !_initialized) return;

    try {
      await _platform.discovery.stopDiscovery();
    } catch (error) {
      _fail('Could not stop discovery: $error');
    } finally {
      _isDiscovering = false;
      _notify();
    }
  }

  @override
  Future<void> connect(CastDevice device) async {
    if (!_isSupported) return;
    await initialize();

    final target = _devicesById[device.id];
    if (target == null) {
      _fail('${device.name} is no longer on the network.');
      return;
    }

    // Report the intent immediately. The SDK's own state change arrives over
    // currentSessionStream a moment later, and until it does Chewie has nothing
    // to name in its "connecting to…" UI.
    _errorDescription = null;
    _connectedDevice = device;
    _connectionState = CastConnectionState.connecting;
    _notify();

    try {
      final started = await _platform.sessions.startSessionWithDevice(target);
      if (!started) {
        _connectedDevice = null;
        _connectionState = CastConnectionState.disconnected;
        _fail('Could not start a session with ${device.name}.');
      }
    } catch (error) {
      _connectedDevice = null;
      _connectionState = CastConnectionState.disconnected;
      _fail('Could not connect to ${device.name}: $error');
    }
  }

  @override
  Future<void> disconnect() async {
    if (!_isSupported || !_initialized) return;

    try {
      await _platform.sessions.endSession();
    } catch (error) {
      _fail('Could not end the session: $error');
      // Chewie is waiting on `disconnected` to take playback back; without it
      // the user is stranded on a casting overlay with a dead session.
      _connectionState = CastConnectionState.disconnected;
      _connectedDevice = null;
      _notify();
    }
  }

  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoPlay = true,
  }) async {
    if (!_isSupported) return;

    _lastMedia = media;

    try {
      await _platform.media.loadMedia(
        toMediaInformation(media),
        autoPlay: autoPlay,
        playPosition: startAt,
      );
      _errorDescription = null;
    } catch (error) {
      _fail('The receiver would not play this media: $error');
    }
  }

  @override
  Future<void> play() async {
    // Once the receiver finishes an item it drops the media session, and play()
    // is silently ignored — the SDK logs "requires a media status with no media
    // status". There is nothing to resume, so start the item over instead.
    if (_finishedItem && _lastMedia != null) {
      await load(_lastMedia!, autoPlay: true);
      return;
    }

    // No media session yet, but something was loaded: the receiver dropped it
    // for a reason other than finishing. Resume where the viewer was rather
    // than from the beginning.
    if (_mediaStatus == null && _lastMedia != null) {
      await load(_lastMedia!, startAt: _position, autoPlay: true);
      return;
    }

    await _transport(() => _platform.media.play(), 'resume');
  }

  /// Whether the receiver finished its item, so there is nothing to resume.
  ///
  /// Deliberately narrower than "idle": a receiver also goes idle when
  /// interrupted, cancelled or erroring, and before the first media status has
  /// arrived there is simply no status yet. Treating those as finished restarts
  /// the item from zero, which loses the viewer's place mid-film.
  bool get _finishedItem {
    final status = _mediaStatus;
    if (status == null) return false;
    return status.playerState == CastMediaPlayerState.idle &&
        status.idleReason == GoogleCastMediaIdleReason.finished;
  }

  @override
  Future<void> pause() => _transport(() => _platform.media.pause(), 'pause');

  @override
  Future<void> seekTo(Duration position) => _transport(
    () => _platform.media.seek(GoogleCastMediaSeekOption(position: position)),
    'seek',
  );

  /// Sets the *device* volume, which is what the Cast SDK exposes — the TV or
  /// speaker's own level, not a per-stream one. Turning it down affects
  /// anything else that receiver is playing too.
  @override
  Future<void> setVolume(double volume) => _transport(() async {
    _platform.sessions.setDeviceVolume(volume.clamp(0.0, 1.0));
  }, 'set the volume');

  @override
  Future<void> setPlaybackSpeed(double speed) => _transport(
    () => _platform.media.setPlaybackRate(speed),
    'change the playback speed',
  );

  @override
  void dispose() {
    _disposed = true;
    // Otherwise discovery keeps the radio busy for the life of the process,
    // which is exactly what stopDiscovery exists to prevent. Fire and forget:
    // dispose cannot await, and a failure here has nothing left to report to.
    if (_isDiscovering && _isSupported && _initialized) {
      _isDiscovering = false;
      unawaited(_platform.discovery.stopDiscovery().catchError((Object _) {}));
    }
    _devicesSub?.cancel();
    _sessionSub?.cancel();
    _mediaStatusSub?.cancel();
    _positionSub?.cancel();
    super.dispose();
  }

  // -- plugin stream handlers -------------------------------------------------

  void _onDevices(List<GoogleCastDevice> devices) {
    _devicesById
      ..clear()
      ..addEntries(devices.map((d) => MapEntry(d.deviceID, d)));

    _devices
      ..clear()
      ..addAll(devices.map(toChewieDevice));

    _notify();
  }

  void _onSession(GoogleCastSession? session) {
    final state = session == null
        ? CastConnectionState.disconnected
        : toChewieConnectionState(session.connectionState);

    _connectionState = state;

    // Keyed on the state alone. The SDK reports a non-null session that is
    // already disconnected - after onSessionStartFailed, and on Android when
    // onSessionEnded fires while currentCastSession is still set - and treating
    // that as "connected to this device" strands the controller: the device
    // stays in _connectedDevice, so Chewie's picker renders it as the current
    // one and refuses to reconnect to it, and _lastMedia stays set, so the next
    // handover sees currentMedia == media and never loads anything.
    if (state.isDisconnected) {
      _connectedDevice = null;
      _lastMedia = null;
      // Nothing is playing remotely any more. Chewie samples the position
      // while connected, so clearing here does not lose the resume point.
      _mediaStatus = null;
      _position = Duration.zero;
      _deviceVolume = null;
      _value = const VideoPlayerValue.uninitialized();
    } else {
      final device = session?.device;
      if (device != null) _connectedDevice = toChewieDevice(device);
      // FIX 3 (:300): setVolume writes the *device* volume, so read it from the
      // session rather than letting the media status' *stream* volume clobber
      // the slider on the next tick. On iOS the two are different numbers.
      if (session != null) {
        _deviceVolume = session.currentDeviceMuted
            ? 0.0
            : session.currentDeviceVolume;
        _value = toPlayerValue(_mediaStatus, _position, volume: _deviceVolume);
      }
    }

    _notify();
  }

  void _onMediaStatus(GoggleCastMediaStatus? status) {
    _mediaStatus = status;
    _value = toPlayerValue(status, _position, volume: _deviceVolume);
    _notify();
  }

  void _onPosition(Duration position) {
    _position = position;
    _value = toPlayerValue(_mediaStatus, position, volume: _deviceVolume);
    _notify();
  }

  // -- helpers ----------------------------------------------------------------

  Future<void> _transport(Future<void> Function() action, String what) async {
    if (!_isSupported) return;

    try {
      await action();
      // The contract says errorDescription is cleared on the next successful
      // operation; without this one transient failure stays pinned forever.
      _errorDescription = null;
    } catch (error) {
      _fail('Could not $what on the receiver: $error');
    }
  }

  void _fail(String message) {
    _errorDescription = message;
    debugPrint('[chewie_cast] $message');
    _notify();
  }

  /// Notifies unless we are already gone — plugin streams can deliver one more
  /// event after cancellation, and notifying a disposed ChangeNotifier throws.
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }
}
