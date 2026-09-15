# Releasing chewie_cast

## Checklist

1. Make sure nothing resolves through a `pubspec_overrides.yaml`, here or in
   `example/`. They are git-ignored, so a leftover one is invisible to
   `git status` while it quietly tests against a local checkout instead of what
   a consumer gets.
2. `flutter pub get`, then `flutter test` and
   `flutter analyze lib test example/lib`.
3. Run the example on a device with a Cast receiver on the same network, and
   with an AirPlay receiver. CI compiles the iOS plugin but cannot exercise it:
   discovery, the route picker and session handover all need real hardware, and
   this is the only thing that catches a broken media path.
4. Update `CHANGELOG.md` and the version in `pubspec.yaml`.
5. `dart pub publish --dry-run`, expecting no warnings.
6. `dart pub publish`, then tag the release commit `vX.Y.Z` and push the tag.

## Notes

* **Verify the version before publishing.** pub.dev releases are permanent; a
  version can be retracted but never replaced.
* The package is MIT, copyright Wolfgang Haupt, published from
  `github.com/a1rwulf/chewie_cast` under a personal pub.dev account. Moving it
  under the `fluttercommunity` org was raised on [chewie#961][pr]; see the
  [transfer guide][transfer].

  Publishing first does not make that harder. pub.dev transfers a package to a
  verified publisher from the package's Admin tab at any time, and publishing
  carries on as normal afterwards. It needs someone to be both an uploader here
  and an admin of that publisher, so it waits on the org either way.

  What does matter: **the transfer is one-way**. pub.dev cannot move a package
  from a publisher back to an individual account. The copyright line is
  unaffected — chewie moved to fluttercommunity years ago and its LICENSE still
  reads "Copyright (c) 2017 Brian Egan".
* `video_player_avfoundation` must stay at ^2.12.0 or newer, even though
  nothing here imports it. `video_player` accepts 2.11, which resolves and then
  mirrors the screen instead of routing video over AirPlay.
* `flutter_chrome_cast` must stay at ^1.4.8 or newer. Earlier versions cannot
  load media on iOS at all — see the CHANGELOG for the two defects involved.

[pr]: https://github.com/fluttercommunity/chewie/pull/961
[transfer]: https://github.com/fluttercommunity/transfer-guide
