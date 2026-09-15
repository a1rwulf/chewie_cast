/// Cast backends for Chewie's casting API.
///
/// Chewie ships the cast UI and the local↔remote handover but no sender, so
/// that a pure-Flutter video player package does not drag the Google Cast SDK
/// into every app that just wants play controls. This package is that sender.
///
/// Google Cast arrives as [ChromecastController], an implementation of Chewie's
/// [ChewieCastController]. AirPlay cannot use that shape — Apple exposes no way
/// to enumerate or connect to routes, and routing an `AVPlayer` to an Apple TV
/// keeps the same player rather than handing over to a separate one — so it
/// comes as a button, an overlay and a signal instead: [AirPlayButton],
/// [AirPlayOverlay] and [AirPlayController]. [AirPlayRoutePicker] is the system
/// AirPlay button, for placing outside the player.
///
/// ```dart
/// final cast = ChromecastController();
/// await cast.initialize();
///
/// final chewie = ChewieController(
///   videoPlayerController: videoPlayerController,
///   castController: cast,
///   castMedia: CastMedia(
///     url: 'https://example.com/video.mp4',
///     mimeType: 'video/mp4',
///     title: 'Big Buck Bunny',
///   ),
/// );
/// ```
///
/// Android and iOS only; see the README for the per-platform setup the Cast SDK
/// requires. On web the controller resolves to an inert stub so a cross-platform
/// app still compiles.
library;

export 'src/airplay/airplay_button.dart';
export 'src/airplay/airplay_controller.dart';
export 'src/airplay/airplay_overlay.dart';
export 'src/airplay/airplay_route_picker.dart';

// dart.library.io covers mobile and desktop; web gets the stub, because
// flutter_chrome_cast imports dart:io and would not compile there at all.
export 'src/chromecast/chromecast_controller_unsupported.dart'
    if (dart.library.io) 'src/chromecast/chromecast_controller.dart';
