import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SharedFile.fromJson', () {
    test('parses every field', () {
      final file = SharedFile.fromJson({
        'value': '/cache/fsi/1/clip.mp4',
        'type': SharedMediaType.VIDEO.index,
        'thumbnail': '/cache/fsi/2/clip.mp4.png',
        'duration': 1500,
        'mimeType': 'video/mp4',
        'message': 'hi',
      });

      expect(file.value, '/cache/fsi/1/clip.mp4');
      expect(file.type, SharedMediaType.VIDEO);
      expect(file.thumbnail, '/cache/fsi/2/clip.mp4.png');
      expect(file.duration, 1500);
      expect(file.mimeType, 'video/mp4');
      expect(file.message, 'hi');
    });

    test('falls back to the legacy "path" key', () {
      final file = SharedFile.fromJson({'path': '/a/b.png', 'type': 2});
      expect(file.value, '/a/b.png');
      expect(file.type, SharedMediaType.IMAGE);
    });

    test(
      'unknown, negative or missing type becomes OTHER instead of throwing',
      () {
        expect(
          SharedFile.fromJson({'value': 'x', 'type': 99}).type,
          SharedMediaType.OTHER,
        );
        expect(
          SharedFile.fromJson({'value': 'x', 'type': -1}).type,
          SharedMediaType.OTHER,
        );
        expect(SharedFile.fromJson({'value': 'x'}).type, SharedMediaType.OTHER);
        expect(
          SharedFile.fromJson({'value': 'x', 'type': 'image'}).type,
          SharedMediaType.OTHER,
        );
      },
    );

    test('accepts a double duration', () {
      expect(
        SharedFile.fromJson({'value': 'x', 'duration': 12.0}).duration,
        12,
      );
    });

    test('toMap round-trips through fromJson', () {
      final original = SharedFile(
        value: 'https://example.com',
        type: SharedMediaType.URL,
        mimeType: 'text/plain',
      );
      final copy = SharedFile.fromJson(original.toMap());
      expect(copy.value, original.value);
      expect(copy.type, original.type);
      expect(copy.mimeType, original.mimeType);
    });
  });
}
