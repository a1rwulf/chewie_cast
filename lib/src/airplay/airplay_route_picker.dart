import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/airplay/airplay_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The system AirPlay button, as UIKit draws it.
///
/// This is a real `AVRoutePickerView`, so tapping it raises the route sheet the
/// way Apple intends, with no undocumented poking at the view's internals.
///
/// It cannot go in a control bar drawn over the video: a platform view is not
/// composited inside a Flutter video player's own widget tree — it lays out and
/// takes touches but paints nothing. Put it beside the player, in an app bar,
/// or anywhere else in ordinary Flutter layout.
///
/// Which button to use is therefore a placement decision. Players conventionally
/// put AirPlay in the controls, where viewers look for it, and `AirPlayButton`
/// is the one that can live there — at the cost of the workaround its own
/// documentation describes. Use this one where the layout allows.
///
/// Renders nothing off iOS, so a cross-platform layout can include it
/// unconditionally.
class AirPlayRoutePicker extends StatefulWidget {
  const AirPlayRoutePicker({
    this.castController,
    this.size = const Size(44, 44),
    this.tintColor,
    this.activeTintColor,
    this.onPresenting,
    super.key,
  });

  /// Ended when the route sheet opens, if it holds a session.
  ///
  /// A receiver and an AirPlay route cannot both carry the video. The tap
  /// happens inside UIKit, so nothing here sees it; the session is ended on the
  /// delegate callback that fires as the sheet appears, which is the earliest
  /// warning there is.
  ///
  /// The user may of course dismiss the sheet without picking anything, having
  /// cost themselves the cast session. Ending it late enough to know better is
  /// not possible: by then the route is already live.
  final ChewieCastController? castController;

  /// UIKit gives the glyph no intrinsic size, so the view needs one. 44pt is
  /// Apple's minimum tap target.
  final Size size;

  /// Glyph colour while no route is active. Defaults to white, matching a
  /// button sitting on a dark player chrome.
  final Color? tintColor;

  /// Glyph colour while a route is active. Defaults to the system blue UIKit
  /// itself uses.
  final Color? activeTintColor;

  /// Called as the route sheet opens, for anything else the app wants to do
  /// first — pausing, say.
  final VoidCallback? onPresenting;

  static const viewType = 'chewie_cast/airplay_route_picker';

  @override
  State<AirPlayRoutePicker> createState() => _AirPlayRoutePickerState();
}

class _AirPlayRoutePickerState extends State<AirPlayRoutePicker> {
  MethodChannel? _channel;

  void _onPlatformViewCreated(int id) {
    _channel = MethodChannel('${AirPlayRoutePicker.viewType}_$id')
      ..setMethodCallHandler(_onCall);
  }

  Future<void> _onCall(MethodCall call) async {
    if (call.method != 'willBeginPresentingRoutes') return;

    widget.onPresenting?.call();

    final cast = widget.castController;
    if (cast != null && cast.isConnected) {
      await cast.disconnect();
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AirPlayController.isSupported) return const SizedBox.shrink();

    return SizedBox(
      width: widget.size.width,
      height: widget.size.height,
      child: UiKitView(
        viewType: AirPlayRoutePicker.viewType,
        onPlatformViewCreated: _onPlatformViewCreated,
        creationParams: <String, dynamic>{
          if (widget.tintColor != null)
            'tintColor': widget.tintColor!.toARGB32(),
          if (widget.activeTintColor != null)
            'activeTintColor': widget.activeTintColor!.toARGB32(),
        },
        creationParamsCodec: const StandardMessageCodec(),
      ),
    );
  }
}
