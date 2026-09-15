import 'package:chewie_cast/src/airplay/airplay_controller.dart';
import 'package:flutter/material.dart';

/// Covers the video while AirPlay is carrying it.
///
/// Pass it as `ChewieController.overlay`, which Chewie places between the video
/// and the controls — exactly where this belongs, since it must hide the stale
/// picture without swallowing taps meant for the controls.
///
/// It is needed rather than cosmetic: once a route is active the local surface
/// stops updating, holding its last frame with texture rendering or going blank
/// with a platform view. Either reads as a stuck player.
class AirPlayOverlay extends StatelessWidget {
  const AirPlayOverlay({
    required this.controller,
    this.label = 'Playing on',
    this.builder,
    super.key,
  });

  final AirPlayController controller;

  /// Prefix shown before the receiver's name.
  final String label;

  /// Replaces the default panel. Receives the route name, which is null if the
  /// system did not report one.
  final Widget Function(BuildContext context, String? routeName)? builder;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.isExternalPlaybackActive) {
          return const SizedBox.shrink();
        }

        final name = controller.routeName;
        return builder?.call(context, name) ?? _defaultPanel(name);
      },
    );
  }

  Widget _defaultPanel(String? routeName) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.airplay, color: Colors.white70, size: 48),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                routeName == null ? label : '$label $routeName',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
