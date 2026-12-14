import 'dart:async';

import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent_platform_interface.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Platform double that records how it is used, like the native side does:
/// the launch content is handed out once, later shares come through [media].
class _FakePlatform extends FlutterSharingIntentPlatform
    with MockPlatformInterfaceMixin {
  _FakePlatform({List<SharedFile>? launch}) : _launch = launch ?? [];

  List<SharedFile> _launch;
  Object? initialError;
  Completer<void>? initialGate;
  final media = StreamController<List<SharedFile>>.broadcast();
  final calls = <String>[];
  int mediaListeners = 0;

  @override
  Future<List<SharedFile>> getInitialSharing() async {
    calls.add('getInitialSharing');
    await initialGate?.future;
    if (initialError != null) throw initialError!;
    final launch = _launch;
    _launch = [];
    return launch;
  }

  @override
  Stream<List<SharedFile>> getMediaStream() {
    calls.add('getMediaStream');
    return Stream.multi((controller) {
      mediaListeners++;
      final sub = media.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = () {
        mediaListeners--;
        return sub.cancel();
      };
    });
  }

  @override
  void reset() {}
}

SharedFile _text(String value) =>
    SharedFile(value: value, type: SharedMediaType.TEXT);

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  late FlutterSharingIntentPlatform original;
  late _FakePlatform platform;
  late FlutterSharingIntent plugin;

  setUp(() {
    original = FlutterSharingIntentPlatform.instance;
  });

  tearDown(() {
    FlutterSharingIntentPlatform.instance = original;
  });

  void use(_FakePlatform fake) {
    platform = fake;
    FlutterSharingIntentPlatform.instance = fake;
    plugin = FlutterSharingIntent.forTesting();
  }

  test('emits the launch content first, then later shares, in order', () async {
    use(_FakePlatform(launch: [_text('launch')]));
    final received = <List<SharedFile>>[];
    final sub = plugin.sharedFiles.listen(received.add);

    await _pump();
    platform.media.add([_text('warm 1')]);
    platform.media.add([_text('warm 2')]);
    await _pump();

    expect(received.map((l) => l.single.value), ['launch', 'warm 1', 'warm 2']);
    await sub.cancel();
  });

  test(
    'reads the launch content before subscribing to the native stream',
    () async {
      use(_FakePlatform(launch: [_text('launch')]));
      final sub = plugin.sharedFiles.listen((_) {});
      await _pump();

      expect(platform.calls, ['getInitialSharing', 'getMediaStream']);
      await sub.cancel();
    },
  );

  test(
    'emits nothing for a normal start (no launch content, empty updates)',
    () async {
      use(_FakePlatform());
      final received = <List<SharedFile>>[];
      final sub = plugin.sharedFiles.listen(received.add);

      await _pump();
      platform.media.add([]);
      await _pump();

      expect(received, isEmpty);
      await sub.cancel();
    },
  );

  test(
    'delivers the launch content once even if the stream is listened to again',
    () async {
      use(_FakePlatform(launch: [_text('launch')]));
      final received = <String>[];

      final first = plugin.sharedFiles.listen(
        (f) => received.add(f.single.value!),
      );
      await _pump();
      await first.cancel();
      await _pump();

      final second = plugin.sharedFiles.listen(
        (f) => received.add(f.single.value!),
      );
      await _pump();
      platform.media.add([_text('later')]);
      await _pump();

      expect(received, ['launch', 'later']);
      await second.cancel();
    },
  );

  test('cancelling stops the native subscription', () async {
    use(_FakePlatform());
    final sub = plugin.sharedFiles.listen((_) {});
    await _pump();
    expect(platform.mediaListeners, 1);

    await sub.cancel();
    await _pump();
    expect(platform.mediaListeners, 0);
  });

  test('leaving before the launch content arrives never subscribes', () async {
    use(
      _FakePlatform(launch: [_text('launch')])..initialGate = Completer<void>(),
    );
    final received = <List<SharedFile>>[];
    final sub = plugin.sharedFiles.listen(received.add);
    await _pump();

    await sub.cancel();
    platform.initialGate!.complete();
    await _pump();

    expect(received, isEmpty);
    expect(platform.mediaListeners, 0);
    expect(platform.calls, ['getInitialSharing']);
  });

  test(
    'a failing launch read is reported but later shares still arrive',
    () async {
      use(_FakePlatform()..initialError = StateError('boom'));
      final received = <String>[];
      final errors = <Object>[];
      final sub = plugin.sharedFiles.listen(
        (f) => received.add(f.single.value!),
        onError: errors.add,
      );

      await _pump();
      platform.media.add([_text('warm')]);
      await _pump();

      expect(errors.single, isA<StateError>());
      expect(received, ['warm']);
      await sub.cancel();
    },
  );

  test('native stream errors are forwarded', () async {
    use(_FakePlatform());
    final errors = <Object>[];
    final sub = plugin.sharedFiles.listen((_) {}, onError: errors.add);
    await _pump();

    platform.media.addError(const FormatException('bad payload'));
    await _pump();

    expect(errors.single, isA<FormatException>());
    await sub.cancel();
  });

  test('is a broadcast stream shared by several listeners', () async {
    use(_FakePlatform());
    final a = <String>[];
    final b = <String>[];
    final subA = plugin.sharedFiles.listen((f) => a.add(f.single.value!));
    final subB = plugin.sharedFiles.listen((f) => b.add(f.single.value!));
    await _pump();

    platform.media.add([_text('x')]);
    await _pump();

    expect(a, ['x']);
    expect(b, ['x']);
    expect(platform.mediaListeners, 1);
    await subA.cancel();
    await subB.cancel();
  });
}
