import AVFoundation
import AVKit
import Flutter
import UIKit

/// Native support for AirPlay.
///
/// Two things cannot be done from Dart. Apple exposes no API to enumerate or
/// select AirPlay routes — `AVRoutePickerView` presents the system's own picker
/// and is the only sanctioned entry point — and nothing reports whether a route
/// is currently carrying the video. This plugin supplies both.
///
/// Google Cast is not handled here; that goes through `flutter_chrome_cast`.
public class ChewieCastPlugin: NSObject, FlutterPlugin {
  private static let routePickerViewType = "chewie_cast/airplay_route_picker"
  private static let routeEventChannel = "chewie_cast/airplay_route_events"

  private var eventSink: FlutterEventSink?

  /// Held while a picker presentation is in flight; the presenter owns the
  /// hidden AVRoutePickerView and nothing else retains it.
  private var routePickerPresenter: RoutePickerPresenter?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ChewieCastPlugin()

    registrar.register(
      AirPlayRoutePickerFactory(messenger: registrar.messenger()),
      withId: routePickerViewType
    )

    let methods = FlutterMethodChannel(
      name: "chewie_cast/airplay",
      binaryMessenger: registrar.messenger()
    )
    methods.setMethodCallHandler { call, result in
      switch call.method {
      case "showRoutePicker":
        instance.showRoutePicker(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let events = FlutterEventChannel(
      name: routeEventChannel,
      binaryMessenger: registrar.messenger()
    )
    events.setStreamHandler(instance)
  }

  /// The current audio route, as `(isAirPlay, name)`.
  ///
  /// A route whose output port is AirPlay means the session has moved off the
  /// device. With `usesExternalPlaybackWhileExternalScreenIsActive` set on the
  /// player — see video_player_avfoundation — the video follows it, and the
  /// local surface goes stale, which is what the overlay covers.
  private static func currentRoute() -> [String: Any] {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    let airPlay = outputs.first { $0.portType == .airPlay }

    return [
      "isAirPlayActive": airPlay != nil,
      "routeName": airPlay?.portName as Any,
    ]
  }

  /// Opens the system AirPlay picker without a visible AVRoutePickerView.
  ///
  /// A platform view cannot be composited inside a Flutter video player's own
  /// widget tree — it lays out and takes touches but paints nothing — so the
  /// button is drawn in Flutter and the picker is triggered here instead.
  ///
  /// This works by tapping the button AVRoutePickerView builds internally.
  /// Apple provides no documented way to present the picker programmatically,
  /// so this reaches into that view's subviews; it is widely used and stable in
  /// practice, but it is not API, and it fails loudly rather than silently if
  /// the internals ever change.
  private func showRoutePicker(result: @escaping FlutterResult) {
    guard
      let window = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })
    else {
      result(
        FlutterError(
          code: "no_window",
          message: "No key window to present the AirPlay picker from.",
          details: nil
        )
      )
      return
    }

    let presenter = RoutePickerPresenter()
    routePickerPresenter = presenter
    presenter.present(in: window) { [weak self] error in
      self?.routePickerPresenter = nil
      result(error)
    }
  }

  @objc private func routeChanged(_ notification: Notification) {
    // Route changes arrive on an arbitrary thread; channel sends must not.
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(ChewieCastPlugin.currentRoute())
    }
  }
}

extension ChewieCastPlugin: FlutterStreamHandler {
  public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(routeChanged(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )

    // Emit the current state immediately, so a listener attaching mid-session
    // is not blind until the next route change.
    events(ChewieCastPlugin.currentRoute())
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(
      self,
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
    eventSink = nil
    return nil
  }
}

/// UIKit's AirPlay button, handed to Flutter as a platform view.
class AirPlayRoutePickerView: NSObject, FlutterPlatformView, AVRoutePickerViewDelegate {
  private let picker: AVRoutePickerView

  /// One channel per view, so several pickers on screen do not talk over each
  /// other.
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    messenger: FlutterBinaryMessenger,
    arguments: Any?
  ) {
    picker = AVRoutePickerView(frame: frame)
    channel = FlutterMethodChannel(
      name: "chewie_cast/airplay_route_picker_\(viewId)",
      binaryMessenger: messenger
    )

    let args = arguments as? [String: Any]
    picker.tintColor = ChewieCastPlugin.color(from: args?["tintColor"]) ?? .white
    picker.activeTintColor =
      ChewieCastPlugin.color(from: args?["activeTintColor"]) ?? .systemBlue
    // Without this the picker favours audio-only endpoints and may not offer an
    // Apple TV at all.
    picker.prioritizesVideoDevices = true

    super.init()

    // The user taps a UIKit view, so Dart never sees the tap itself. The
    // delegate is the only warning that a route is about to be chosen, which is
    // what lets a cast session be ended before one is.
    picker.delegate = self
  }

  func view() -> UIView { picker }

  func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    channel.invokeMethod("willBeginPresentingRoutes", arguments: nil)
  }

  func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    channel.invokeMethod("didEndPresentingRoutes", arguments: nil)
  }
}

class AirPlayRoutePickerFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    AirPlayRoutePickerView(
      frame: frame,
      viewId: viewId,
      messenger: messenger,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

extension ChewieCastPlugin {
  /// Decodes an ARGB integer from Dart into a UIColor.
  static func color(from value: Any?) -> UIColor? {
    guard let argb = value as? Int else { return nil }

    return UIColor(
      red: CGFloat((argb >> 16) & 0xFF) / 255.0,
      green: CGFloat((argb >> 8) & 0xFF) / 255.0,
      blue: CGFloat(argb & 0xFF) / 255.0,
      alpha: CGFloat((argb >> 24) & 0xFF) / 255.0
    )
  }
}

/// Raises the system AirPlay route picker, and reports whether it appeared.
///
/// `AVRoutePickerView` has no API for presenting itself; the only way to raise
/// the sheet is to trigger the button it builds for its own use, which is
/// undocumented and can quietly do nothing. Success is therefore taken from
/// `AVRoutePickerViewDelegate` rather than assumed from the button having been
/// poked, so a picker that never appears reaches the app's `onPickerFailed`
/// instead of looking like it worked.
private final class RoutePickerPresenter: NSObject, AVRoutePickerViewDelegate {
  /// How long to wait for the sheet before calling it a failure. Generous:
  /// a false "it did not open" while the sheet is coming up would be worse
  /// than the silence this replaces.
  private static let presentationTimeout: TimeInterval = 2.0

  private var picker: AVRoutePickerView?
  private var completion: ((FlutterError?) -> Void)?
  private var didPresent = false

  func present(in window: UIWindow, completion: @escaping (FlutterError?) -> Void) {
    self.completion = completion

    // Must be in the hierarchy for the button to present anything, but it need
    // not be seen.
    let picker = AVRoutePickerView(
      frame: CGRect(x: -100, y: -100, width: 44, height: 44)
    )
    picker.prioritizesVideoDevices = true
    picker.delegate = self
    picker.alpha = 0.0
    window.addSubview(picker)
    self.picker = picker

    guard let button = picker.subviews.compactMap({ $0 as? UIButton }).first else {
      finish(
        FlutterError(
          code: "unavailable",
          message: "AVRoutePickerView exposed no button to trigger.",
          details: nil
        )
      )
      return
    }

    button.sendActions(for: .touchUpInside)

    DispatchQueue.main.asyncAfter(deadline: .now() + Self.presentationTimeout) {
      [weak self] in
      guard let self, !self.didPresent else { return }
      self.finish(
        FlutterError(
          code: "not_presented",
          message:
            "The system did not present the AirPlay picker. The undocumented "
            + "route into AVRoutePickerView may have stopped working on this "
            + "iOS version.",
          details: nil
        )
      )
    }
  }

  func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    didPresent = true
    // Reports success, but leaves the view attached: the sheet is presented
    // from it, and tearing it down now would take the sheet with it.
    completion?(nil)
    completion = nil
  }

  func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    cleanUp()
  }

  private func finish(_ error: FlutterError?) {
    completion?(error)
    completion = nil
    cleanUp()
  }

  private func cleanUp() {
    picker?.removeFromSuperview()
    picker = nil
  }
}
