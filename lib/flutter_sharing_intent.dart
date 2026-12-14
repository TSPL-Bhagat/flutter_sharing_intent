import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_sharing_intent/model/sharing_file.dart';

import 'flutter_sharing_intent_platform_interface.dart';

// Flutter registers the Windows / Linux implementation (plain Dart, uses dart:io) from this library.
// The stub keeps web builds, which have no dart:io, free of it.
export 'src/desktop_export_stub.dart'
    if (dart.library.io) 'flutter_sharing_intent_desktop.dart'
    show FlutterSharingIntentDesktop;

class FlutterSharingIntent {
  static FlutterSharingIntent instance = FlutterSharingIntent._();
  factory FlutterSharingIntent() => instance;
  Stream<List<SharedFile>>? _streamMedia;
  Stream<List<SharedFile>>? _sharedFiles;

  FlutterSharingIntent._();

  /// A separate instance with its own cached streams, so tests can swap the
  /// platform without inheriting state from the shared [instance].
  @visibleForTesting
  FlutterSharingIntent.forTesting();

  Future<String?> getPlatformVersion() {
    return FlutterSharingIntentPlatform.instance.getPlatformVersion();
  }

  /// Everything shared into the app, in order, delivered exactly once: first the
  /// content that **launched** the app (if any), then every share that arrives
  /// while the app is running (foreground or background).
  ///
  /// This is the simplest way to use the plugin; it replaces calling
  /// [getInitialSharing] and [getMediaStream] yourself and needs no [reset]:
  ///
  /// ```dart
  /// final sub = FlutterSharingIntent.instance.sharedFiles.listen((files) {
  ///   // handle files, whether the app was closed, in the background or open
  /// });
  /// ```
  ///
  /// It is a broadcast stream. Listen at start-up: a share that arrives before
  /// the first listener is kept and delivered to it. Because it consumes the
  /// launch content itself, do not also call [getInitialSharing] for the same
  /// data. Empty updates are not emitted.
  Stream<List<SharedFile>> get sharedFiles =>
      _sharedFiles ??= _createSharedFiles();

  Stream<List<SharedFile>> _createSharedFiles() {
    late final StreamController<List<SharedFile>> controller;
    StreamSubscription<List<SharedFile>>? subscription;
    // Bumped on every listen/cancel so a start-up that was still waiting for the
    // launch content when the listener left can tell it has been superseded.
    var generation = 0;

    controller = StreamController<List<SharedFile>>.broadcast(
      onListen: () async {
        final current = ++generation;
        // Order matters: reading the launch content first also clears the
        // native cached copy, so subscribing afterwards cannot deliver it twice.
        var initial = const <SharedFile>[];
        Object? initialError;
        StackTrace? initialStackTrace;
        try {
          initial = await getInitialSharing();
        } catch (error, stackTrace) {
          initialError = error;
          initialStackTrace = stackTrace;
        }
        if (current != generation || !controller.hasListener) return;

        // A failed start-up read is reported, but must not stop later shares.
        if (initialError != null) {
          controller.addError(initialError, initialStackTrace);
        }
        if (initial.isNotEmpty) controller.add(initial);
        subscription = getMediaStream()
            .where((files) => files.isNotEmpty)
            .listen(controller.add, onError: controller.addError);
      },
      onCancel: () async {
        generation++;
        final active = subscription;
        subscription = null;
        await active?.cancel();
      },
    );
    return controller.stream;
  }

  /// Returns the content the app was launched with (cold start: the app was
  /// not running when the user shared into it), or an empty list when it was
  /// started normally. The data is handed out once; a second call returns an
  /// empty list.
  ///
  /// Shared files are copied into the app's own storage (Android: cache,
  /// iOS: App Group container), so the returned paths stay readable. Copies
  /// older than 7 days are cleaned up automatically; delete them earlier
  /// yourself once you no longer need them.
  Future<List<SharedFile>> getInitialSharing() {
    return FlutterSharingIntentPlatform.instance.getInitialSharing();
  }

  /// Call this method if you already consumed the callback
  /// and don't want the same callback again
  void reset() {
    return FlutterSharingIntentPlatform.instance.reset();
  }

  /// Sets up a broadcast stream for receiving incoming media share change events.
  ///
  /// Returns a broadcast [Stream] which emits events to listeners as follows:
  /// Errors occurring during stream activation or deactivation are reported
  /// through the `FlutterError` facility. Stream activation happens only when
  /// stream listener count changes from 0 to 1. Stream deactivation happens
  /// only when stream listener count changes from 1 to 0.
  ///
  /// Use this for content shared while the app is already running (in the
  /// foreground or background). Content that *launched* the app is returned by
  /// [getInitialSharing], so call both, as in the README example.
  ///
  /// NOTE: for a cold start, Android only delivers the launch content through
  /// [getInitialSharing]. iOS may additionally emit it to the first stream
  /// listener, so handle both sources with the same code (it is identical data).
  Stream<List<SharedFile>> getMediaStream() {
    _streamMedia ??= FlutterSharingIntentPlatform.instance.getMediaStream();
    return _streamMedia!;
  }

  /// Windows and Linux only (ignored elsewhere): hand over the arguments the app was started with,
  /// so files the user opened with the app (and links passed on the command line) arrive through
  /// [sharedFiles] like a share on mobile. Call it from `main` before `runApp`:
  ///
  /// ```dart
  /// void main(List<String> args) {
  ///   FlutterSharingIntent.instance.handleLaunchArguments(args);
  ///   runApp(const MyApp());
  /// }
  /// ```
  void handleLaunchArguments(List<String> arguments) {
    FlutterSharingIntentPlatform.instance.setLaunchArguments(arguments);
  }

  /// Returns the accumulated native-side debug log (attachment processing,
  /// App Group read/write, and app-launch hand-off events) as plain text.
  /// Useful for diagnosing sharing issues without an attached debugger.
  Future<String> getDebugLogs() {
    return FlutterSharingIntentPlatform.instance.getDebugLogs();
  }

  /// Clears the accumulated native-side debug log.
  Future<void> clearDebugLogs() {
    return FlutterSharingIntentPlatform.instance.clearDebugLogs();
  }

  /// Opens the native share sheet with the current debug log so it can be
  /// sent to a developer for troubleshooting.
  Future<void> shareDebugLogs() {
    return FlutterSharingIntentPlatform.instance.shareDebugLogs();
  }
}
