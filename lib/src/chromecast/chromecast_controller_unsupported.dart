import 'package:chewie/chewie.dart';
import 'package:video_player/video_player.dart';

/// Google's sample Media Receiver.
///
/// Declared here too so the constant resolves in web builds.
const String kDefaultReceiverApplicationId = 'CC1AD845';

/// The web stand-in for the real [ChromecastController].
///
/// `flutter_chrome_cast` imports `dart:io`, so merely importing it would break
/// a web build. This stub is selected instead, letting an app that targets web
/// alongside mobile depend on this package and construct the controller
/// unconditionally.
///
/// Everything here is inert: no devices are ever found, so Chewie's cast button
/// opens a picker that stays empty. Hide it with
/// `ChewieController.allowCasting: false`, or pass no `castController` at all,
/// when you would rather it not appear on web.
class ChromecastController extends ChewieCastController {
  ChromecastController({
    this.receiverApplicationId = kDefaultReceiverApplicationId,
  });

  final String receiverApplicationId;

  /// Always false on web — there is no Cast SDK here.
  static bool get isSupported => false;

  @override
  List<CastDevice> get devices => const [];

  @override
  bool get isDiscovering => false;

  @override
  CastConnectionState get connectionState => CastConnectionState.disconnected;

  @override
  CastDevice? get connectedDevice => null;

  @override
  String? get errorDescription => null;

  @override
  VideoPlayerValue get value => const VideoPlayerValue.uninitialized();

  /// No-op, for call-site parity with the real implementation.
  Future<void> initialize() async {}

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> connect(CastDevice device) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoPlay = true,
  }) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}
}
