import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/airplay/airplay_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// An AirPlay button for a video player's controls.
///
/// The glyph is drawn in Flutter rather than being UIKit's
/// `AVRoutePickerView`. That is not a stylistic choice: a platform view cannot
/// be composited inside a Flutter video player's own widget tree — it lays out
/// and receives touches but paints nothing — so a real route picker placed in
/// the control bar is invisible. Drawing it here also means it fades with the
/// rest of the controls, which a platform view cannot do either.
///
/// Tapping asks the platform to present the system picker. See
/// `ChewieCastPlugin.showRoutePicker` for the caveat that carries.
///
/// Renders nothing off iOS.
class AirPlayButton extends StatelessWidget {
  const AirPlayButton({
    this.controller,
    this.castController,
    this.size,
    this.color,
    this.activeColor,
    this.padding,
    this.onPickerFailed,
    super.key,
  });

  /// Tints the button while a route is active, if supplied.
  final AirPlayController? controller;

  /// Ends this session before opening the picker.
  ///
  /// A receiver and an AirPlay route are mutually exclusive outputs: while
  /// casting, the local player is paused and the receiver holds the video, so
  /// routing that paused player to an Apple TV achieves nothing. Supplying the
  /// cast controller makes choosing AirPlay stop casting first, rather than
  /// leaving the user to do it by hand.
  ///
  /// The reverse cannot be automated — Apple owns route selection, so nothing
  /// here can end an AirPlay route when a cast session starts.
  final ChewieCastController? castController;

  /// Overrides the size taken from the surrounding control bar.
  final double? size;

  /// Overrides the tint taken from the surrounding control bar.
  final Color? color;

  /// Tint while routed. Defaults to the theme's primary colour.
  final Color? activeColor;

  /// Overrides the padding taken from the surrounding control bar.
  ///
  /// Control bars are frequently shorter than their nominal height, so padding
  /// the bar itself does not use leaves the glyph less room than it needs and
  /// it paints outside its box. Defaulting to the bar's own value keeps this
  /// button sitting exactly where the buttons beside it do.
  final EdgeInsets? padding;

  /// Called if the picker could not be presented, which on iOS means the
  /// undocumented route into `AVRoutePickerView` stopped working.
  final void Function(Object error)? onPickerFailed;

  static const _channel = MethodChannel('chewie_cast/airplay');

  Future<void> _showPicker() async {
    // Everything is inside the try, and it catches more than PlatformException.
    // This runs from onTap, which drops the future, so anything thrown becomes
    // an unhandled async error: the picker silently never opens and
    // onPickerFailed - the documented hook for exactly that - never fires.
    // MissingPluginException is the realistic one (the Dart package added but
    // plugin registration did not take), and disconnect() belongs in here too
    // because it is an interface call any backend an app supplies may throw
    // from.
    try {
      // Stop casting first; the two cannot both carry the video.
      final cast = castController;
      if (cast != null && cast.isConnected) {
        await cast.disconnect();
      }

      await _channel.invokeMethod<void>('showRoutePicker');
    } catch (error) {
      debugPrint('[chewie_cast] could not present the AirPlay picker: $error');
      onPickerFailed?.call(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AirPlayController.isSupported) return const SizedBox.shrink();

    // Match the bar this landed in, unless told otherwise.
    final style = ChewieControlStyle.maybeOf(context);

    final listenable = controller;
    if (listenable == null) return _button(context, style, active: false);

    // The tint must be computed inside the builder. Building the widget out
    // here and returning that same instance from the builder is a no-op:
    // Element.updateChild short-circuits when the widget is identical, so the
    // button would never take on activeColor when a route starts - which is
    // the whole reason it is given a controller.
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) =>
          _button(context, style, active: listenable.isExternalPlaybackActive),
    );
  }

  Widget _button(
    BuildContext context,
    ChewieControlStyle? style, {
    required bool active,
  }) {
    final tint = active
        ? (activeColor ?? Theme.of(context).colorScheme.primary)
        : (color ?? style?.iconColor ?? Colors.white);

    final Widget button = GestureDetector(
      onTap: _showPicker,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Padding(
          padding: padding ?? style?.padding ?? const EdgeInsets.all(8),
          child: Icon(
            Icons.airplay,
            size: size ?? style?.iconSize ?? 24,
            color: tint,
          ),
        ),
      ),
    );

    return style?.decorate(button) ?? button;
  }
}
