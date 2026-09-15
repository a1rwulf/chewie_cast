import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reports whether AirPlay is currently carrying playback.
///
/// AirPlay is not a cast backend in Chewie's sense and deliberately does not
/// implement `ChewieCastController`. There is nothing to enumerate — Apple owns
/// route selection — and nothing to hand over: the same `AVPlayer` keeps
/// playing, merely routed elsewhere. All that is needed is to know when that
/// has happened, so the stale local surface can be covered.
///
/// The app owns this object; create one and dispose it when done.
///
/// iOS only. Everywhere else it stays inert, reporting no active route, so a
/// cross-platform app can construct it unconditionally.
class AirPlayController extends ChangeNotifier
    implements ValueListenable<bool> {
  AirPlayController() {
    if (isSupported) _subscribe();
  }

  static const _events = EventChannel('chewie_cast/airplay_route_events');

  /// One stream for every controller in the process.
  ///
  /// Each call to `receiveBroadcastStream()` builds an independent stream that
  /// wires up its own onListen/onCancel, while the native side keeps a single
  /// event sink and a single route observer. Two controllers alive at once -
  /// which happens whenever one screen's initState runs before the previous
  /// screen's dispose - would have the second overwrite the sink and then the
  /// first's dispose tear it down, leaving the live controller deaf and the
  /// overlay stuck over a stale surface.
  ///
  /// Listening to one shared stream instead lets Flutter's broadcast controller
  /// ref-count for us: the native subscription is opened for the first listener
  /// and closed only when the last one goes.
  static Stream<dynamic>? _sharedEvents;

  static Stream<dynamic> get _routeEvents =>
      _sharedEvents ??= _events.receiveBroadcastStream();

  /// Whether this platform can report AirPlay routes at all.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  StreamSubscription<dynamic>? _subscription;

  bool _isExternalPlaybackActive = false;
  String? _routeName;

  /// Whether an AirPlay route currently carries playback.
  ///
  /// True means the video has left the device, so whatever the local surface is
  /// showing is stale — a frozen frame with texture rendering, or nothing at
  /// all with a platform view.
  bool get isExternalPlaybackActive => _isExternalPlaybackActive;

  /// The receiver's name, e.g. `Living Room Apple TV`, when routed.
  String? get routeName => _routeName;

  /// Same as [isExternalPlaybackActive], under the name `ValueListenable`
  /// gives it.
  ///
  /// This is what makes the controller droppable straight into Chewie's
  /// `externalPlayback`, so Chewie knows the local surface is not what the
  /// viewer is looking at:
  ///
  /// ```dart
  /// ChewieController(
  ///   videoPlayerController: videoPlayerController,
  ///   externalPlayback: airPlayController,
  /// );
  /// ```
  @override
  bool get value => _isExternalPlaybackActive;

  void _subscribe() {
    _subscription = _routeEvents.listen(
      (dynamic event) {
        final map = (event as Map?)?.cast<String, dynamic>();
        if (map == null) return;

        final active = map['isAirPlayActive'] as bool? ?? false;
        final name = map['routeName'] as String?;

        if (active == _isExternalPlaybackActive && name == _routeName) return;

        _isExternalPlaybackActive = active;
        _routeName = name;
        notifyListeners();
      },
      onError: (Object error) {
        // A dead route stream must not leave the overlay stuck over the video.
        debugPrint('[chewie_cast] AirPlay route stream failed: $error');
        if (!_isExternalPlaybackActive) return;
        _isExternalPlaybackActive = false;
        _routeName = null;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
