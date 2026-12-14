import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent_method_channel.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';

void main() {
  MethodChannelFlutterSharingIntent platform =
      MethodChannelFlutterSharingIntent();
  const MethodChannel channel = MethodChannel('flutter_sharing_intent');

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          return '42';
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('getPlatformVersion', () async {
    expect(await platform.getPlatformVersion(), '42');
  });

  group('getInitialSharing', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    void mockInitial(Object? payload) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            expect(call.method, 'getInitialSharing');
            return payload;
          });
    }

    test(
      'returns an empty list when nothing was shared (native null)',
      () async {
        mockInitial(null);
        expect(await platform.getInitialSharing(), isEmpty);
      },
    );

    test('decodes the JSON payload sent by the native side', () async {
      mockInitial(
        jsonEncode([
          {'value': '/tmp/a.png', 'type': 2, 'mimeType': 'image/png'},
          {'value': 'hello', 'type': 0},
        ]),
      );
      final files = await platform.getInitialSharing();
      expect(files, hasLength(2));
      expect(files[0].type, SharedMediaType.IMAGE);
      expect(files[0].mimeType, 'image/png');
      expect(files[1].type, SharedMediaType.TEXT);
      expect(files[1].value, 'hello');
    });
  });

  group('getMediaStream', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(platform.eventChannel, null);
    });

    test('decodes events and maps a null event to an empty list', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            platform.eventChannel,
            MockStreamHandler.inline(
              onListen: (arguments, events) {
                expect(arguments, 'sharing');
                events.success(
                  jsonEncode([
                    {'value': 'https://example.com', 'type': 1},
                  ]),
                );
                events.success(null);
                events.endOfStream();
              },
            ),
          );

      final batches = await platform.getMediaStream().toList();
      expect(batches, hasLength(2));
      expect(batches[0].single.type, SharedMediaType.URL);
      expect(batches[0].single.value, 'https://example.com');
      expect(batches[1], isEmpty);
    });
  });
}
