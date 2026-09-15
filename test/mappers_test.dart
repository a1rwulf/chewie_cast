import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/chromecast/mappers.dart';
import 'package:flutter_chrome_cast/entities/cast_device.dart';
import 'package:flutter_chrome_cast/entities/cast_media_status.dart';
import 'package:flutter_chrome_cast/entities/media_information.dart';
import 'package:flutter_chrome_cast/entities/media_metadata/generic_media_metadata.dart';
import 'package:flutter_chrome_cast/enums/connection_state.dart';
import 'package:flutter_chrome_cast/enums/idle_reason.dart';
import 'package:flutter_chrome_cast/enums/player_state.dart';
import 'package:flutter_chrome_cast/enums/repeat_mode.dart';
import 'package:flutter_test/flutter_test.dart';

GoogleCastDevice _device({
  String id = 'living-room',
  String name = 'Living Room TV',
  String? modelName = 'Chromecast Ultra',
}) {
  return GoogleCastDevice(
    deviceID: id,
    friendlyName: name,
    modelName: modelName,
    statusText: null,
    deviceVersion: '1.0',
    isOnLocalNetwork: true,
    category: 'cast',
    uniqueID: id,
  );
}

GoggleCastMediaStatus _status({
  CastMediaPlayerState playerState = CastMediaPlayerState.playing,
  GoogleCastMediaIdleReason? idleReason,
  Duration? duration = const Duration(minutes: 5),
  num volume = 1.0,
  bool isMuted = false,
  num playbackRate = 1.0,
}) {
  return GoggleCastMediaStatus(
    mediaSessionID: 1,
    playerState: playerState,
    idleReason: idleReason,
    playbackRate: playbackRate,
    volume: volume,
    isMuted: isMuted,
    repeatMode: GoogleCastMediaRepeatMode.off,
    mediaInformation: duration == null
        ? null
        : GoogleCastMediaInformation(
            contentId: 'x',
            streamType: CastMediaStreamType.buffered,
            contentType: 'video/mp4',
            duration: duration,
          ),
  );
}

void main() {
  group('connection state', () {
    test('maps every Cast SDK state onto a Chewie one', () {
      expect(
        toChewieConnectionState(GoogleCastConnectState.disconnected),
        CastConnectionState.disconnected,
      );
      expect(
        toChewieConnectionState(GoogleCastConnectState.connecting),
        CastConnectionState.connecting,
      );
      expect(
        toChewieConnectionState(GoogleCastConnectState.connected),
        CastConnectionState.connected,
      );
      expect(
        toChewieConnectionState(GoogleCastConnectState.disconnecting),
        CastConnectionState.disconnecting,
      );
    });
  });

  group('device', () {
    test('carries the identity the picker renders', () {
      final device = toChewieDevice(_device());

      expect(device.id, 'living-room');
      expect(device.name, 'Living Room TV');
      expect(device.modelName, 'Chromecast Ultra');
    });

    test('tolerates a receiver that reports no model', () {
      expect(toChewieDevice(_device(modelName: null)).modelName, isNull);
    });
  });

  group('player value', () {
    test('is uninitialized before any media is loaded', () {
      expect(toPlayerValue(null, Duration.zero).isInitialized, isFalse);
    });

    test('folds status and the separately-reported position together', () {
      final value = toPlayerValue(_status(), const Duration(seconds: 42));

      expect(value.isInitialized, isTrue);
      expect(value.duration, const Duration(minutes: 5));
      expect(value.position, const Duration(seconds: 42));
      expect(value.isPlaying, isTrue);
      expect(value.isBuffering, isFalse);
    });

    test('treats loading and buffering alike', () {
      expect(
        toPlayerValue(
          _status(playerState: CastMediaPlayerState.buffering),
          Duration.zero,
        ).isBuffering,
        isTrue,
      );
      expect(
        toPlayerValue(
          _status(playerState: CastMediaPlayerState.loading),
          Duration.zero,
        ).isBuffering,
        isTrue,
      );
    });

    test('is not playing while paused', () {
      final value = toPlayerValue(
        _status(playerState: CastMediaPlayerState.paused),
        Duration.zero,
      );

      expect(value.isPlaying, isFalse);
      expect(value.isBuffering, isFalse);
    });

    test('reports completion only when idle because it finished', () {
      expect(
        toPlayerValue(
          _status(
            playerState: CastMediaPlayerState.idle,
            idleReason: GoogleCastMediaIdleReason.finished,
          ),
          Duration.zero,
        ).isCompleted,
        isTrue,
      );
      expect(
        toPlayerValue(
          _status(
            playerState: CastMediaPlayerState.idle,
            idleReason: GoogleCastMediaIdleReason.interrupted,
          ),
          Duration.zero,
        ).isCompleted,
        isFalse,
      );
    });

    test('reports a muted receiver as zero volume', () {
      // Chewie's mute button reads volume alone, so a muted receiver that still
      // reports its remembered level would render as unmuted.
      final value = toPlayerValue(
        _status(volume: 0.8, isMuted: true),
        Duration.zero,
      );

      expect(value.volume, 0.0);
    });

    test('passes the receiver volume and rate through when not muted', () {
      final value = toPlayerValue(
        _status(volume: 0.6, playbackRate: 1.5),
        Duration.zero,
      );

      expect(value.volume, closeTo(0.6, 1e-9));
      expect(value.playbackSpeed, closeTo(1.5, 1e-9));
    });

    test('survives a receiver that has not reported a duration yet', () {
      // Real receivers report "initialized" before they know the length.
      final value = toPlayerValue(_status(duration: null), Duration.zero);

      expect(value.isInitialized, isTrue);
      expect(value.duration, Duration.zero);
    });
  });

  group('media information', () {
    test('sends the URL as both content id and content URL', () {
      final info = toMediaInformation(
        const CastMedia(url: 'https://example.com/video.mp4'),
      );

      expect(info.contentId, 'https://example.com/video.mp4');
      expect(info.contentUrl, Uri.parse('https://example.com/video.mp4'));
    });

    test('prefers an explicit mime type over the guess', () {
      final info = toMediaInformation(
        const CastMedia(
          url: 'https://example.com/stream.m3u8',
          mimeType: 'video/mp4',
        ),
      );

      expect(info.contentType, 'video/mp4');
    });

    test('marks live streams so the receiver picks a live UI', () {
      expect(
        toMediaInformation(
          const CastMedia(url: 'https://example.com/live.m3u8', isLive: true),
        ).streamType,
        CastMediaStreamType.live,
      );
      expect(
        toMediaInformation(
          const CastMedia(url: 'https://example.com/vod.mp4'),
        ).streamType,
        CastMediaStreamType.buffered,
      );
    });

    test('carries title, subtitle and artwork to the TV', () {
      final info = toMediaInformation(
        const CastMedia(
          url: 'https://example.com/video.mp4',
          title: 'Big Buck Bunny',
          subtitle: 'Episode 1',
          posterUrl: 'https://example.com/poster.jpg',
        ),
      );

      final metadata = info.metadata! as GoogleCastGenericMediaMetadata;
      expect(metadata.title, 'Big Buck Bunny');
      expect(metadata.subtitle, 'Episode 1');
      expect(metadata.images, hasLength(1));
      expect(metadata.images!.single.url.host, 'example.com');
    });

    test('omits customData entirely when there are no headers', () {
      expect(
        toMediaInformation(
          const CastMedia(url: 'https://example.com/video.mp4'),
        ).customData,
        isNull,
      );
    });

    test('passes headers through customData for a custom receiver', () {
      final info = toMediaInformation(
        const CastMedia(
          url: 'https://example.com/video.mp4',
          headers: {'Authorization': 'Bearer token'},
        ),
      );

      expect(info.customData, {
        'headers': {'Authorization': 'Bearer token'},
      });
    });
  });

  group('content type guessing', () {
    test('recognises the streaming manifest formats', () {
      expect(guessContentType('https://e.com/a.m3u8'), 'application/x-mpegURL');
      expect(guessContentType('https://e.com/a.mpd'), 'application/dash+xml');
    });

    test('recognises common container extensions', () {
      expect(guessContentType('https://e.com/a.webm'), 'video/webm');
      expect(guessContentType('https://e.com/a.mov'), 'video/quicktime');
      expect(guessContentType('https://e.com/a.mp3'), 'audio/mpeg');
    });

    test('ignores query strings when looking at the extension', () {
      expect(
        guessContentType('https://e.com/a.m3u8?token=abc&x=.mp4'),
        'application/x-mpegURL',
      );
    });

    test('is case insensitive', () {
      expect(guessContentType('https://e.com/A.M3U8'), 'application/x-mpegURL');
    });

    test('falls back to mp4 rather than sending nothing', () {
      // Receivers reject media with no content type outright.
      expect(guessContentType('https://e.com/stream'), 'video/mp4');
    });
  });
}
