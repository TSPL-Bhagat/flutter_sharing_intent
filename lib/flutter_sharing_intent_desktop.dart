import 'dart:async';
import 'dart:io';

import 'package:flutter_sharing_intent/model/sharing_file.dart';

import 'flutter_sharing_intent_platform_interface.dart';
import 'src/file_kind.dart';

/// Windows and Linux. The system hands "Open with" files and links to the app as command-line
/// arguments, which Flutter passes to `main`. Give them to the plugin:
///
/// ```dart
/// void main(List<String> args) {
///   FlutterSharingIntent.instance.handleLaunchArguments(args);
///   runApp(const MyApp());
/// }
/// ```
///
/// No native code is involved, so this is plain Dart.
class FlutterSharingIntentDesktop extends FlutterSharingIntentPlatform {
  /// Registered automatically by Flutter on Windows and Linux.
  static void registerWith() {
    FlutterSharingIntentPlatform.instance = FlutterSharingIntentDesktop();
  }

  final _controller = StreamController<List<SharedFile>>.broadcast();
  List<SharedFile>? _initial;

  @override
  Future<String?> getPlatformVersion() async => Platform.operatingSystemVersion;

  @override
  void setLaunchArguments(List<String> arguments) {
    final files = parseArguments(arguments);
    if (files.isEmpty) return;
    if (_controller.hasListener) {
      _controller.add(files);
    } else {
      _initial = [...?_initial, ...files];
    }
  }

  @override
  Future<List<SharedFile>> getInitialSharing() async {
    final initial = _initial ?? const <SharedFile>[];
    _initial = null;
    return initial;
  }

  @override
  void reset() => _initial = null;

  @override
  Stream<List<SharedFile>> getMediaStream() => _controller.stream;

  @override
  Future<String> getDebugLogs() async => '';

  @override
  Future<void> clearDebugLogs() async {}

  @override
  Future<void> shareDebugLogs() async {}

  /// Turns command-line arguments into shared items: existing files become files, `http(s)://` and
  /// `mailto:` become links, everything else (flags, unknown words) is ignored.
  static List<SharedFile> parseArguments(List<String> arguments) {
    final items = <SharedFile>[];
    for (final argument in arguments) {
      if (argument.isEmpty || argument.startsWith('-')) continue;
      final lower = argument.toLowerCase();
      if (lower.startsWith('http://') ||
          lower.startsWith('https://') ||
          lower.startsWith('mailto:')) {
        items.add(
          SharedFile(
            value: argument,
            type: SharedMediaType.URL,
            isViewAction: true,
          ),
        );
        continue;
      }
      final path = lower.startsWith('file://')
          ? Uri.tryParse(argument)?.toFilePath() ?? argument
          : argument;
      if (!File(path).existsSync()) continue;
      final name = path.split(RegExp(r'[/\\]')).last;
      final mime = FileKind.mimeTypeOf(name);
      items.add(
        SharedFile(
          value: File(path).absolute.path,
          type: FileKind.typeOf(name, mimeType: mime),
          mimeType: mime,
          isViewAction: true,
        ),
      );
    }
    return items;
  }
}
