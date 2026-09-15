# chewie_cast

Cast backends for [Chewie](https://pub.dev/packages/chewie)'s casting API:
Google Cast (Chromecast) on Android and iOS, and AirPlay on iOS.

Chewie ships the cast UI and the local↔remote handover, but deliberately no
sender: a pure-Flutter video player package has no business dragging the Google
Cast SDK, its native dependencies and its permission requirements into every app
that just wants play controls. This package is that sender.

## Installation

```sh
flutter pub add chewie_cast
```

Requires `chewie` 1.17.0 or newer, the first release carrying the casting API
this package implements. Google Cast also needs per-platform configuration
before discovery finds anything — see [Platform setup](#platform-setup).

## Google Cast

```dart
import 'package:chewie/chewie.dart';
import 'package:chewie_cast/chewie_cast.dart';

// Create once and keep it — the app owns this, not Chewie.
final cast = ChromecastController();
await cast.initialize();

final chewie = ChewieController(
  videoPlayerController: videoPlayerController,
  castController: cast,
  castMedia: const CastMedia(
    url: 'https://example.com/video.mp4',
    mimeType: 'video/mp4',
    title: 'Big Buck Bunny',
  ),
);
```

That is the whole integration. Chewie's control bars grow a cast button, tapping
it scans and shows a device picker, and connecting moves playback to the TV —
pausing locally, resuming on the receiver at the same position, and handing it
back on disconnect.

`initialize()` is optional in the sense that `startDiscovery()` calls it if you
have not; calling it at app start is still better, because it picks up a session
still running from a previous launch before the user goes looking for it.

Dispose it when casting should stop being possible:

```dart
@override
void dispose() {
  cast.dispose();
  super.dispose();
}
```

### The media URL is fetched by the TV

`castMedia.url` is fetched by the receiver, not by the phone. It has to be
reachable from the TV — a `localhost` URL, a LAN-only address, or a `file://`
path will fail. This is why Chewie cannot derive it from your
`VideoPlayerController` and asks for it explicitly.

**It must also be served with CORS headers.** Google's Default Media Receiver
refuses media without an `Access-Control-Allow-Origin` header. This is worth
calling out because the failure is so misleading: the URL plays perfectly on the
phone, the receiver accepts the LOAD and reports `loading`, and only then does it
drop to idle with `idleReason: error`. Nothing in that sequence mentions CORS.

Verified against an NVIDIA Shield: `media.w3.org` (no CORS header) fails exactly
that way, while sources sending `Access-Control-Allow-Origin: *` play.

If `mimeType` is omitted it is guessed from the extension (`.m3u8`, `.mpd`,
`.webm`, `.mov`, `.mp3`, …), falling back to `video/mp4`. Receivers reject media
with no content type at all, so set it explicitly when you know it.

## AirPlay

AirPlay is not a cast backend and deliberately does not implement
`ChewieCastController`. There is nothing to enumerate — Apple owns route
selection — and nothing to hand over, because the same `AVPlayer` keeps playing,
merely routed elsewhere. So it arrives as a button, an overlay and a signal:

```dart
final airPlay = AirPlayController();

ChewieController(
  videoPlayerController: videoPlayerController,

  // Sits in the control bar and takes the surrounding skin's styling.
  additionalControls: (_) => [
    AirPlayButton(
      controller: airPlay,
      // Optional: picking a route ends this Cast session first, since a
      // receiver and an AirPlay route cannot both carry the video.
      castController: cast,
    ),
  ],

  // Covers the local surface while a route has the video, which would
  // otherwise show a frozen frame.
  overlay: AirPlayOverlay(controller: airPlay),

  // Tells Chewie the video has left this device, so it stops drawing its
  // buffering spinner over the overlay: the television reports its own
  // loading state on the screen the viewer is actually watching.
  externalPlayback: airPlay,
);
```

Dispose it with the rest of your controllers. Off iOS the controller stays
inert and the button renders nothing, so a cross-platform app can construct
both unconditionally.

`AirPlayController.isExternalPlaybackActive` and `.routeName` are there if you
would rather build your own UI than use `AirPlayOverlay`.

### Two AirPlay buttons, and which to use

Which one is right is a placement decision, and neither answer is wrong.

`AirPlayButton` goes in the control bar, next to the cast button, fading with
the rest of the controls. That is where viewers look for it — it is where every
player puts it — so this is the one most apps want.

```dart
ChewieController(
  additionalControls: (_) => [AirPlayButton(controller: airPlay)],
);
```

The cost is under the hood. Apple exposes no way to present the route sheet
programmatically: `AVRoutePickerView` is a view the user taps, and has no method
for raising it. So this button draws its glyph in Flutter and raises the sheet
by reaching into a hidden picker's private view hierarchy for the `UIButton`
AVKit builds for itself, and sending it a touch. Both of those are
implementation detail Apple can change in a point release.

It reports rather than pretends when that happens: no button to find, or no
`routePickerViewWillBeginPresentingRoutes` from the delegate within two seconds,
and `onPickerFailed` is called. Handle it.

`AirPlayRoutePicker` is the real `AVRoutePickerView`, tapped by the user, with
none of that. Use it where the layout allows — an app bar, a row beside the
player, anywhere in ordinary Flutter layout.

```dart
AppBar(actions: const [AirPlayRoutePicker()]),
```

It cannot go in the control bar, which is why the other exists. A platform view
is not composited inside a Flutter video player's own widget tree: it lays out
and takes touches but paints nothing, so a real picker placed over the video is
invisible, and it could not fade with the controls either.

### Using the system button with Chewie

There is no flag to turn off. `AirPlayButton` is only in the control bar because
you put it in `additionalControls`, so leaving it out is all "off" means:

```dart
final airPlay = AirPlayController();

Column(
  children: [
    Row(
      children: [
        const Text('Big Buck Bunny'),
        const Spacer(),
        // The system button, outside the player's widget tree.
        AirPlayRoutePicker(tintColor: Theme.of(context).iconTheme.color),
      ],
    ),
    Chewie(
      controller: ChewieController(
        videoPlayerController: videoPlayerController,

        // No AirPlayButton here. Everything else about AirPlay is unchanged:
        // the overlay still covers the stale local surface, and Chewie still
        // needs telling that the video left the device.
        overlay: AirPlayOverlay(controller: airPlay),
        externalPlayback: airPlay,
      ),
    ),
  ],
);
```

`AirPlayController` is needed either way. It is what drives the overlay and
`externalPlayback`, and it reports routes however they were chosen — including
from Control Centre, which neither button is involved in.

**Both buttons end a cast session before routing**, because a receiver and an
AirPlay route cannot both carry the video. Give either one the sender:

```dart
AirPlayRoutePicker(castController: cast),
```

The tap on the system button happens inside UIKit, so the session is ended on
`AVRoutePickerViewDelegate`'s callback as the sheet opens — the earliest warning
there is. A user who then dismisses the sheet without picking anything has cost
themselves the session; waiting long enough to know better is not possible,
since by then the route is already live.

`onPresenting` fires at the same moment, for anything else the app wants to do
first.

### AirPlay needs `video_player_avfoundation` 2.12.0

iOS hands the *video* to the TV only when the `AVPlayer` uses external playback
while an external screen is active; otherwise choosing an AirPlay route moves
the audio and mirrors the screen. `video_player_avfoundation` turns that on from
**2.12.0** ([flutter/packages#12490](https://github.com/flutter/packages/pull/12490)),
with nothing for the app to configure.

This package requires 2.12.0, because `video_player` itself still accepts 2.11,
which resolves fine and then AirPlay appears to work while quietly doing the
wrong thing. An app that pins `video_player_avfoundation` lower will fail to
resolve rather than ship that.

## Platform setup

The Cast SDK needs per-platform configuration. Without it discovery silently
finds nothing.

### Requirements

* **iOS 15.0 minimum.** The Cast SDK enforces it (`s.platform = :ios, '15.0'`),
  and a lower deployment target fails the build outright with "increase your
  app's minimum platform version".
* **Android `minSdkVersion 21`** or higher.

### Android

In
`android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />

<application ...>
  <meta-data
      android:name="com.google.android.gms.cast.framework.OPTIONS_PROVIDER_CLASS_NAME"
      android:value="com.felnanuke.google_cast.GoogleCastOptionsProvider" />

  <service
      android:name="com.google.android.gms.cast.framework.media.MediaNotificationService"
      android:exported="false"
      android:foregroundServiceType="mediaPlayback" />
</application>
```

### iOS

In `ios/Runner/Info.plist`:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>${PRODUCT_NAME} uses the local network to discover Cast-enabled devices.</string>
<key>NSBonjourServices</key>
<array>
    <string>_CC1AD845._googlecast._tcp</string>
    <string>_googlecast._tcp</string>
</array>
```

Swap `CC1AD845` for your own receiver application ID if you set one. iOS 14+
prompts the user for local network access the first time discovery runs; if they
decline, no devices will ever appear.

### Web and desktop

`flutter_chrome_cast` imports `dart:io` and has no web implementation, so on web
this package resolves to an inert stub: it compiles, finds no devices, and does
nothing. A cross-platform app can construct `ChromecastController`
unconditionally without breaking its web build.

Chewie's cast button would still appear on web, opening an empty picker. Hide it
where casting cannot work:

```dart
allowCasting: ChromecastController.isSupported,
```

Desktop gets the real implementation at compile time but reports `isSupported`
as false at runtime and stays inert, since the plugin has no macOS, Windows or
Linux side.

## Receiver application

By default this casts to Google's styled Media Receiver (`CC1AD845`), which
plays ordinary streams with no registration. Register your own receiver with the
[Google Cast SDK Developer Console](https://cast.google.com/publish) and pass it
in when you need custom behaviour such as DRM or authenticated fetches:

```dart
ChromecastController(receiverApplicationId: 'YOUR_APP_ID');
```

Remember to update the `NSBonjourServices` entry to match.

### Shipping a Cast app

This package is MIT, but the Cast SDK it drives is not: an app that ships Google
Cast is subject to Google's own terms and to the
[Cast design checklist](https://developers.google.com/cast/docs/design_checklist),
which governs things like when the cast button is visible and how a session is
presented. Chewie's cast UI follows the usual shape, but the checklist applies
to your app, not to this package. AirPlay likewise carries Apple's trademark
guidelines for naming and iconography.

## Known limitations

These come from the Cast SDK and the default receiver, not from Chewie:

- **`CastMedia.headers` needs a custom receiver.** The default Media Receiver
  ignores them. They are forwarded in the media's `customData` under a `headers`
  key, so a custom receiver can read them and authenticate its own fetch.
- **`setVolume` sets the *device* volume.** The Cast SDK exposes the receiver's
  own level, not a per-stream one, so turning it down affects anything else that
  receiver is playing.
- **Seek resolution is one second.** The plugin sends positions to the native
  side as whole seconds.
- **No buffered ranges.** The receiver does not report them, so Chewie's
  progress bar shows no buffered region while casting.
- **`looping` stays local.** Receivers manage their own queue, so a looping
  `ChewieController` does not loop on the TV; the session goes idle at the end
  of the item.
- **Play after an item finishes restarts it from zero.** When a receiver
  finishes media it discards the media session, and `play()` is silently ignored
  — the SDK logs "requires a media status with no media status". There is
  nothing to resume, so `ChromecastController` re-loads the last media instead.
  Restarting from the beginning is the sensible reading of "play" at that point,
  but it is a behaviour, not an accident.

## Development

`pubspec.yaml` requires `chewie` ^1.17.0, the first release carrying the casting
API this package implements, so a consuming app needs nothing beyond adding this
package.

When working against an unreleased Chewie — a branch, or a local checkout — put
it in a git-ignored `pubspec_overrides.yaml`, in this package and in the app:

```yaml
dependency_overrides:
  chewie:
    path: ../chewie
```

Note that pub treats a different source as a different package, so a git or path
`chewie` and a hosted one are a resolution conflict rather than a preference:
every package in the graph that depends on `chewie` has to be overridden to the
same source.

To run the example on an iOS device, create a git-ignored
`example/ios/Flutter/Signing.xcconfig` with your team:

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
EXAMPLE_BUNDLE_ID = com.yourcompany.chewieCastExample
```

Run the tests with `flutter test`. They cover the translation layer — connection
states, player values, media information and content-type guessing — which is
where a cast backend quietly goes wrong; the parts that require a receiver on
the network are not covered.
