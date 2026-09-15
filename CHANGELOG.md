## 1.0.0

First public release: Google Cast and AirPlay backends for Chewie's casting API.

### Google Cast

* `ChromecastController` implements Chewie's `ChewieCastController` on top of
  `flutter_chrome_cast`: discovery, session management and remote playback,
  with the receiver's status mirrored back into Chewie's controls.
* Validated end to end against an NVIDIA Shield from iOS: discovery, session,
  handover at the local position, playback, and restart after the receiver
  finishes an item.

### AirPlay (iOS)

* `AirPlayButton` is a route-aware button for Chewie's control bar, and
  `AirPlayOverlay` stands in for the video while it plays on the external
  display.
* `AirPlayRoutePicker` is the system AirPlay button, a real
  `AVRoutePickerView`, for placing outside the player. It avoids the workaround
  `AirPlayButton` needs in order to live inside the control bar.
* `AirPlayController` reports whether a route is active. It is a
  `ValueListenable<bool>`, so it can be handed to Chewie's `externalPlayback`
  to stop the controls drawing over the AirPlay overlay.
* Choosing an AirPlay route, from either button, ends any Cast session first.
  A receiver and an AirPlay route cannot both carry the video.

### Requirements

* `chewie` 1.17.0, the first release carrying the casting API.
* `video_player_avfoundation` 2.12.0, the first release that routes video over
  AirPlay. Older versions move only the audio and mirror the screen.
* `flutter_chrome_cast` 1.4.8. Two defects in its iOS media path were found
  during this work and fixed upstream in that release: a dropped `contentID`
  made every `LOAD` fail, and non-canonical metadata keys meant titles never
  displayed.
* iOS 15.0 and Android `minSdkVersion` 21, both set by the Cast SDK.
* Web gets an inert stub, so an app that also targets web still compiles.
