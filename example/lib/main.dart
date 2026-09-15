// Demonstrates the two ways chewie_cast hands video to a TV.
//
// Google Cast is a backend for Chewie's casting API: give ChewieController a
// ChromecastController and a CastMedia, and Chewie's own cast button, device
// picker and overlay do the rest.
//
// AirPlay cannot work that way — Apple exposes no way to enumerate or connect
// to routes, and routing an AVPlayer to an Apple TV keeps the same player — so
// it comes as a button and an overlay you place yourself.

import 'package:chewie/chewie.dart';
import 'package:chewie_cast/chewie_cast.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const ChewieCastDemo());

/// The receiver fetches this itself, so it has to be a URL the TV can reach.
/// A file on the phone, or anything behind localhost, will not play.
const String _videoUrl = 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';

class ChewieCastDemo extends StatelessWidget {
  const ChewieCastDemo({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'chewie_cast example',
      home: Scaffold(
        appBar: AppBar(title: const Text('chewie_cast')),
        body: const Center(child: _Player()),
      ),
    );
  }
}

class _Player extends StatefulWidget {
  const _Player();

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  late final VideoPlayerController _videoPlayerController;
  ChewieController? _chewieController;

  /// The Google Cast sender. Owned by the app rather than by Chewie, so a
  /// session survives rebuilding the player.
  final ChromecastController _cast = ChromecastController();

  /// Reports whether AirPlay currently has the video, so the overlay can say so.
  final AirPlayController _airPlay = AirPlayController();

  @override
  void initState() {
    super.initState();
    // Optional — startDiscovery() would do it — but doing it at startup picks
    // up a session still running from a previous launch.
    _cast.initialize();
    _setUpPlayer();
  }

  Future<void> _setUpPlayer() async {
    _videoPlayerController = VideoPlayerController.networkUrl(
      Uri.parse(_videoUrl),
    );
    await _videoPlayerController.initialize();
    if (!mounted) return;

    setState(() {
      _chewieController = ChewieController(
        videoPlayerController: _videoPlayerController,
        autoPlay: false,
        looping: false,

        // Google Cast: this is the whole integration. Chewie grows a cast
        // button, scans on tap, and moves playback to the receiver.
        castController: _cast,
        castMedia: const CastMedia(
          url: _videoUrl,
          mimeType: 'application/x-mpegURL',
          title: 'chewie_cast example',
          subtitle: 'Playing from the example app',
        ),

        // AirPlay: a button in the control bar, styled by the surrounding skin.
        additionalControls: (_) => [
          AirPlayButton(
            controller: _airPlay,
            // Picking an AirPlay route ends any Cast session first; a receiver
            // and an AirPlay route cannot both carry the video.
            castController: _cast,
          ),
        ],
        // Says "AirPlaying to <name>" over the video while a route has it.
        overlay: AirPlayOverlay(controller: _airPlay),
        // And tells Chewie the video has left the device, so it stops drawing
        // its buffering spinner over that overlay.
        externalPlayback: _airPlay,
      );
    });
  }

  @override
  void dispose() {
    _videoPlayerController.dispose();
    _chewieController?.dispose();
    _cast.dispose();
    _airPlay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _chewieController;
    if (controller == null) {
      return const CircularProgressIndicator();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Chewie(controller: controller),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // The system AirPlay button. It lives out here rather than in the
            // control bar because a platform view is not composited inside the
            // player's own widget tree; see the README. Given the sender, it
            // ends a cast session before a route takes the video.
            AirPlayRoutePicker(
              tintColor: Theme.of(context).iconTheme.color,
              castController: _cast,
            ),
          ],
        ),
      ],
    );
  }
}
