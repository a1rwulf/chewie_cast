import 'package:chewie/chewie.dart';
import 'package:chewie_cast/src/airplay/airplay_button.dart';
import 'package:chewie_cast/src/airplay/airplay_controller.dart';
import 'package:chewie_cast/src/airplay/airplay_overlay.dart';
import 'package:chewie_cast/src/airplay/airplay_route_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _routeChannel = 'chewie_cast/airplay_route_events';
const _methodChannel = MethodChannel('chewie_cast/airplay');

/// Drives the native route stream the controller listens to.
class _RouteHandler extends MockStreamHandler {
  MockStreamHandlerEventSink? _sink;
  int listenCount = 0;
  int cancelCount = 0;

  void send({required bool active, String? routeName}) {
    _sink?.success(<String, dynamic>{
      'isAirPlayActive': active,
      'routeName': routeName,
    });
  }

  void fail(Object error) =>
      _sink?.error(code: 'boom', message: error.toString());

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    listenCount++;
    _sink = events;
  }

  @override
  void onCancel(Object? arguments) {
    cancelCount++;
    _sink = null;
  }
}

/// A cast backend the AirPlay button can be asked to disconnect.
class _FakeCast extends ChewieCastController {
  _FakeCast({this.connected = true, this.throwOnDisconnect = false});

  final bool connected;
  final bool throwOnDisconnect;
  int disconnectCount = 0;

  @override
  bool get isConnected => connected;

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    if (throwOnDisconnect) throw StateError('backend blew up');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RouteHandler routes;

  /// A widget test that runs as iOS, which is the only platform AirPlay has.
  ///
  /// The override cannot live in setUp: testWidgets asserts every foundation
  /// debug variable is unset again by the time the body ends.
  void iosTestWidgets(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(description, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  /// Fires the platform view's "the sheet is opening" callback.
  ///
  /// The native side sends this from AVRoutePickerViewDelegate on a channel
  /// named for the view id, so the test has to use the id that was actually
  /// handed out - the counter is per process and climbs with every view any
  /// test creates.
  Future<void> presentRoutes(WidgetTester tester, int viewId) async {
    // Creating the view is asynchronous; until it finishes the widget has not
    // been told its id and has no channel to listen on.
    await tester.pumpAndSettle();
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          '${AirPlayRoutePicker.viewType}_$viewId',
          codec.encodeMethodCall(const MethodCall('willBeginPresentingRoutes')),
          (_) {},
        );
    await tester.pump();
  }

  /// Delivers a route event inside a widget test.
  ///
  /// The tester runs on a fake clock, so the platform message never arrives on
  /// a plain pump; runAsync gives it the real async turn it needs.
  Future<void> sendRoute(
    WidgetTester tester, {
    required bool active,
    String? routeName,
  }) async {
    await tester.runAsync(() async {
      routes.send(active: active, routeName: routeName);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
  }

  setUp(() {
    routes = _RouteHandler();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(const EventChannel(_routeChannel), routes);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(const EventChannel(_routeChannel), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_methodChannel, null);
  });

  group('AirPlayController', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('starts inert', () {
      final controller = AirPlayController();
      addTearDown(controller.dispose);

      expect(controller.isExternalPlaybackActive, isFalse);
      expect(controller.routeName, isNull);
    });

    test('reports a route becoming active', () async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);
      await pumpEventQueue();

      routes.send(active: true, routeName: 'Living Room Apple TV');
      await pumpEventQueue();

      expect(controller.isExternalPlaybackActive, isTrue);
      expect(controller.routeName, 'Living Room Apple TV');
      expect(notified, 1);
    });

    test('does not notify when nothing changed', () async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      routes.send(active: true, routeName: 'Apple TV');
      await pumpEventQueue();

      var notified = 0;
      controller.addListener(() => notified++);
      routes.send(active: true, routeName: 'Apple TV');
      await pumpEventQueue();

      expect(notified, 0);
    });

    test('a failing stream clears the route rather than sticking', () async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      routes.send(active: true, routeName: 'Apple TV');
      await pumpEventQueue();

      routes.fail(StateError('stream died'));
      await pumpEventQueue();

      // A dead stream must not leave the overlay stuck over the video.
      expect(controller.isExternalPlaybackActive, isFalse);
      expect(controller.routeName, isNull);
    });

    test('two controllers share one native subscription', () async {
      final first = AirPlayController();
      await pumpEventQueue();
      final second = AirPlayController();
      await pumpEventQueue();

      // The native side keeps a single sink; a second onListen would overwrite
      // it and the first dispose would then tear it down under the live one.
      expect(routes.listenCount, 1);

      first.dispose();
      await pumpEventQueue();
      expect(routes.cancelCount, 0);

      routes.send(active: true, routeName: 'Apple TV');
      await pumpEventQueue();
      expect(second.isExternalPlaybackActive, isTrue);

      second.dispose();
    });

    test('doubles as a ValueListenable for Chewie', () async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await pumpEventQueue();

      // What lets it be handed straight to ChewieController.externalPlayback.
      expect(controller, isA<ValueListenable<bool>>());
      expect(controller.value, isFalse);

      routes.send(active: true, routeName: 'Apple TV');
      await pumpEventQueue();

      expect(controller.value, isTrue);
      expect(controller.value, controller.isExternalPlaybackActive);
    });

    test('is inert off iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final controller = AirPlayController();
      addTearDown(controller.dispose);

      expect(AirPlayController.isSupported, isFalse);
      expect(controller.isExternalPlaybackActive, isFalse);
    });
  });

  group('AirPlayButton', () {
    Future<void> pumpButton(WidgetTester tester, Widget button) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Center(child: button)),
        ),
      );
    }

    iosTestWidgets('renders nothing off iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      await pumpButton(tester, const AirPlayButton());

      expect(find.byIcon(Icons.airplay), findsNothing);
    });

    iosTestWidgets('tints itself when a route becomes active', (tester) async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await pumpButton(
        tester,
        AirPlayButton(controller: controller, activeColor: Colors.red),
      );
      await tester.pump();

      expect(
        tester.widget<Icon>(find.byIcon(Icons.airplay)).color,
        isNot(Colors.red),
      );

      await sendRoute(tester, active: true, routeName: 'Apple TV');

      // The whole reason the button takes a controller. Building the widget
      // outside the AnimatedBuilder made this never happen.
      expect(tester.widget<Icon>(find.byIcon(Icons.airplay)).color, Colors.red);
    });

    iosTestWidgets('takes the surrounding bar styling', (tester) async {
      await pumpButton(
        tester,
        const ChewieControlStyle(
          iconSize: 33,
          iconColor: Colors.green,
          padding: EdgeInsets.all(4),
          decorate: _noDecoration,
          child: AirPlayButton(),
        ),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.airplay));
      expect(icon.size, 33);
      expect(icon.color, Colors.green);
    });

    iosTestWidgets('asks the platform for the picker', (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (call) async {
            calls.add(call.method);
            return null;
          });

      await pumpButton(tester, const AirPlayButton());
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      expect(calls, ['showRoutePicker']);
    });

    iosTestWidgets('ends a cast session before routing', (tester) async {
      final cast = _FakeCast();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (_) async => null);

      await pumpButton(tester, AirPlayButton(castController: cast));
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      // A receiver and an AirPlay route cannot both carry the video.
      expect(cast.disconnectCount, 1);
    });

    iosTestWidgets('reports a picker the platform would not open', (
      tester,
    ) async {
      Object? reported;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (_) async {
            throw PlatformException(code: 'no-picker');
          });

      await pumpButton(
        tester,
        AirPlayButton(onPickerFailed: (error) => reported = error),
      );
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      expect(reported, isA<PlatformException>());
    });

    iosTestWidgets('reports a missing plugin rather than throwing', (
      tester,
    ) async {
      Object? reported;
      // What an app whose plugin registration did not take gets back. Thrown
      // explicitly rather than relying on an unregistered channel, so the test
      // asserts our handling rather than the messenger's default.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (_) async {
            throw MissingPluginException('no implementation found');
          });

      await pumpButton(
        tester,
        AirPlayButton(onPickerFailed: (error) => reported = error),
      );
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      expect(reported, isA<MissingPluginException>());
    });

    iosTestWidgets('reports a backend that throws on disconnect', (
      tester,
    ) async {
      final cast = _FakeCast(throwOnDisconnect: true);
      Object? reported;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (_) async => null);

      await pumpButton(
        tester,
        AirPlayButton(
          castController: cast,
          onPickerFailed: (error) => reported = error,
        ),
      );
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      expect(reported, isA<StateError>());
    });

    iosTestWidgets('does not disconnect a backend that is not casting', (
      tester,
    ) async {
      final cast = _FakeCast(connected: false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_methodChannel, (_) async => null);

      await pumpButton(tester, AirPlayButton(castController: cast));
      await tester.tap(find.byIcon(Icons.airplay));
      await tester.pumpAndSettle();

      expect(cast.disconnectCount, 0);
    });
  });

  group('AirPlayRoutePicker', () {
    // A UiKitView is never really created in a widget test, so
    // onPlatformViewCreated - and with it the per-view channel the native
    // delegate talks over - would never fire. Answering 'create' is enough.
    late int viewId;

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform_views, (
            call,
          ) async {
            if (call.method == 'create') {
              viewId = (call.arguments as Map)['id'] as int;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform_views, null);
    });

    iosTestWidgets('hosts the real UIKit picker', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AirPlayRoutePicker())),
      );

      final view = tester.widget<UiKitView>(find.byType(UiKitView));
      expect(view.viewType, 'chewie_cast/airplay_route_picker');

      // Sized here because UIKit gives the glyph no intrinsic size; without a
      // box the platform view collapses.
      final box = tester.getSize(find.byType(AirPlayRoutePicker));
      expect(box, const Size(44, 44));
    });

    iosTestWidgets('passes colours through as ARGB', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AirPlayRoutePicker(
              tintColor: Color(0xFF102030),
              activeTintColor: Color(0xFF405060),
            ),
          ),
        ),
      );

      final params =
          tester.widget<UiKitView>(find.byType(UiKitView)).creationParams
              as Map<String, dynamic>;
      expect(params['tintColor'], 0xFF102030);
      expect(params['activeTintColor'], 0xFF405060);
    });

    testWidgets('renders nothing off iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AirPlayRoutePicker())),
      );

      expect(find.byType(UiKitView), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    iosTestWidgets('ends a cast session when the sheet opens', (tester) async {
      final cast = _FakeCast();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AirPlayRoutePicker(castController: cast)),
        ),
      );

      await presentRoutes(tester, viewId);

      // The tap lands inside UIKit, so this delegate callback is the earliest
      // warning that a route is about to take the video from a receiver that
      // cannot share it.
      expect(cast.disconnectCount, 1);
    });

    iosTestWidgets('leaves a backend alone that is not casting', (
      tester,
    ) async {
      final cast = _FakeCast(connected: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AirPlayRoutePicker(castController: cast)),
        ),
      );

      await presentRoutes(tester, viewId);

      expect(cast.disconnectCount, 0);
    });

    iosTestWidgets('tells the app the sheet is opening', (tester) async {
      var presenting = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AirPlayRoutePicker(onPresenting: () => presenting++),
          ),
        ),
      );

      await presentRoutes(tester, viewId);

      expect(presenting, 1);
    });
  });

  group('AirPlayOverlay', () {
    iosTestWidgets('shows nothing until a route is active', (tester) async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(home: AirPlayOverlay(controller: controller)),
      );

      expect(find.byType(ColoredBox), findsNothing);
    });

    iosTestWidgets('names the receiver once routed', (tester) async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AirPlayOverlay(controller: controller)),
      );
      await tester.pump();

      await sendRoute(tester, active: true, routeName: 'Living Room Apple TV');

      expect(find.textContaining('Living Room Apple TV'), findsOneWidget);
      expect(find.textContaining('Playing on'), findsOneWidget);
    });

    iosTestWidgets('a custom builder replaces the panel', (tester) async {
      final controller = AirPlayController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AirPlayOverlay(
            controller: controller,
            builder: (context, name) => Text('mine: $name'),
          ),
        ),
      );
      await tester.pump();

      await sendRoute(tester, active: true, routeName: 'Apple TV');

      expect(find.text('mine: Apple TV'), findsOneWidget);
    });
  });
}

Widget _noDecoration(Widget child) => child;
