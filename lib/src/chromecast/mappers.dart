import 'package:chewie/chewie.dart';
import 'package:flutter_chrome_cast/common/image.dart';
import 'package:flutter_chrome_cast/entities/cast_device.dart';
import 'package:flutter_chrome_cast/entities/cast_media_status.dart';
import 'package:flutter_chrome_cast/entities/media_information.dart';
import 'package:flutter_chrome_cast/entities/media_metadata/generic_media_metadata.dart';
import 'package:flutter_chrome_cast/enums/connection_state.dart';
import 'package:flutter_chrome_cast/enums/idle_reason.dart';
import 'package:flutter_chrome_cast/enums/player_state.dart';
import 'package:video_player/video_player.dart';

/// Translation between the Google Cast SDK's vocabulary and Chewie's.
///
/// Kept as free functions with no plugin state so they can be tested without a
/// receiver, a device, or a method channel — which is most of what can go
/// quietly wrong in a cast backend.

/// The Cast SDK's connection states line up one-for-one with Chewie's.
CastConnectionState toChewieConnectionState(GoogleCastConnectState state) {
  switch (state) {
    case GoogleCastConnectState.disconnected:
      return CastConnectionState.disconnected;
    case GoogleCastConnectState.connecting:
      return CastConnectionState.connecting;
    case GoogleCastConnectState.connected:
      return CastConnectionState.connected;
    case GoogleCastConnectState.disconnecting:
      return CastConnectionState.disconnecting;
  }
}

/// A discovered receiver, in the shape Chewie's picker renders.
CastDevice toChewieDevice(GoogleCastDevice device) {
  return CastDevice(
    id: device.deviceID,
    name: device.friendlyName,
    modelName: device.modelName,
  );
}

/// Folds the receiver's media status and its separately-reported position into
/// the [VideoPlayerValue] Chewie's controls read.
///
/// [status] is null before any media has been loaded, which is reported as
/// uninitialized so the controls sit idle rather than showing a zero-length
/// video.
VideoPlayerValue toPlayerValue(
  GoggleCastMediaStatus? status,
  Duration position, {

  /// The receiver's device volume, when the session has reported one.
  ///
  /// Preferred over the status' stream volume because that is not what
  /// `setVolume` writes: on iOS the SDK's setter addresses the device level
  /// while the media status carries the stream level, so reading the latter
  /// snaps a just-dragged slider back.
  double? volume,
}) {
  if (status == null) {
    return const VideoPlayerValue.uninitialized();
  }

  final duration = status.mediaInformation?.duration ?? Duration.zero;
  final state = status.playerState;
  final isFinished =
      state == CastMediaPlayerState.idle &&
      status.idleReason == GoogleCastMediaIdleReason.finished;

  return VideoPlayerValue(
    duration: duration,
    position: position,
    isInitialized: true,
    isPlaying: state == CastMediaPlayerState.playing,
    // The receiver distinguishes "fetching more data" from "still opening the
    // stream"; to the controls both mean the spinner.
    isBuffering:
        state == CastMediaPlayerState.buffering ||
        state == CastMediaPlayerState.loading,
    isCompleted: isFinished,
    // Chewie's mute button reads volume alone, so a muted receiver has to
    // report zero rather than its remembered level.
    volume: volume ?? (status.isMuted ? 0.0 : status.volume.toDouble()),
    playbackSpeed: status.playbackRate.toDouble(),
    // The receiver already holds the whole stream's buffer state internally and
    // reports nothing about it, so the bar shows no buffered range while
    // casting.
    buffered: const [],
  );
}

/// Builds the payload the receiver is asked to play.
///
/// The base [GoogleCastMediaInformation] is used rather than either platform
/// subclass: `loadMedia` only ever calls `toMap()` on it, and the base map is
/// what both the Android and iOS channels expect.
GoogleCastMediaInformation toMediaInformation(CastMedia media) {
  final poster = media.posterUrl;

  return GoogleCastMediaInformation(
    contentId: media.url,
    contentUrl: Uri.parse(media.url),
    contentType: media.mimeType ?? guessContentType(media.url),
    streamType: media.isLive
        ? CastMediaStreamType.live
        : CastMediaStreamType.buffered,
    metadata: GoogleCastGenericMediaMetadata(
      title: media.title,
      subtitle: media.subtitle,
      images: poster == null ? null : [GoogleCastImage(url: Uri.parse(poster))],
    ),
    // The default Media Receiver ignores these; a custom receiver can read
    // them out of customData to authenticate its own fetch. See the README.
    customData: media.headers.isEmpty ? null : {'headers': media.headers},
  );
}

/// Guesses a content type from the URL when [CastMedia.mimeType] is not set.
///
/// Receivers reject media with no content type outright, so a wrong-but-plausible
/// guess beats sending nothing. Anything unrecognised falls back to `video/mp4`,
/// which is what the vast majority of streams are.
String guessContentType(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();

  if (path.endsWith('.m3u8')) return 'application/x-mpegURL';
  if (path.endsWith('.mpd')) return 'application/dash+xml';
  if (path.endsWith('.webm')) return 'video/webm';
  if (path.endsWith('.mkv')) return 'video/x-matroska';
  if (path.endsWith('.mov')) return 'video/quicktime';
  if (path.endsWith('.m4a')) return 'audio/mp4';
  if (path.endsWith('.mp3')) return 'audio/mpeg';

  return 'video/mp4';
}
