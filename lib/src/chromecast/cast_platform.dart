import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/_discovery_manager/discovery_manager.dart';
import 'package:flutter_chrome_cast/_discovery_manager/discovery_manager_platform_interface.dart';
import 'package:flutter_chrome_cast/_google_cast_context/google_cast_context.dart';
import 'package:flutter_chrome_cast/_remote_media_client/remote_media_client.dart';
import 'package:flutter_chrome_cast/_remote_media_client/remote_media_client_platform.dart';
import 'package:flutter_chrome_cast/_session_manager/cast_session_manager.dart';
import 'package:flutter_chrome_cast/_session_manager/cast_session_manager_platform.dart';
import 'package:flutter_chrome_cast/entities/cast_options.dart';

/// The slice of the Cast SDK [ChromecastController] talks to.
///
/// The plugin exposes its managers as `X.instance` getters with no setter, and
/// gates them on `Platform.isAndroid`, so a controller that reached for them
/// directly could not be exercised anywhere but a phone. Naming the surface
/// here instead means tests can supply the whole SDK, and the three managers
/// are already abstract platform interfaces so a fake only has to implement
/// what it is asked for.
///
/// Not part of the public API.
abstract class CastPlatform {
  /// Whether the Cast SDK exists on this platform at all.
  bool get isSupported;

  /// Which set of [GoogleCastOptions] the SDK wants.
  bool get isAndroid;

  Future<bool> setSharedInstanceWithOptions(GoogleCastOptions options);

  GoogleCastDiscoveryManagerPlatformInterface get discovery;
  GoogleCastSessionManagerPlatformInterface get sessions;
  GoogleCastRemoteMediaClientPlatformInterface get media;
}

/// The real SDK.
///
/// Every manager is reached lazily: touching `X.instance` builds method
/// channels, which is wasted work — and on an unsupported platform, wrong —
/// until something actually casts.
class LiveCastPlatform implements CastPlatform {
  const LiveCastPlatform();

  @override
  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  bool get isAndroid => !kIsWeb && Platform.isAndroid;

  @override
  Future<bool> setSharedInstanceWithOptions(GoogleCastOptions options) =>
      GoogleCastContext.instance.setSharedInstanceWithOptions(options);

  @override
  GoogleCastDiscoveryManagerPlatformInterface get discovery =>
      GoogleCastDiscoveryManager.instance;

  @override
  GoogleCastSessionManagerPlatformInterface get sessions =>
      GoogleCastSessionManager.instance;

  @override
  GoogleCastRemoteMediaClientPlatformInterface get media =>
      GoogleCastRemoteMediaClient.instance;
}
