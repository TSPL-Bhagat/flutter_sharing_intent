import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SharedFile kind helpers', () {
    test('pdf by mime type or extension', () {
      expect(
        SharedFile(
          value: '/x/a',
          type: SharedMediaType.FILE,
          mimeType: 'application/pdf',
        ).isPdf,
        isTrue,
      );
      expect(
        SharedFile(value: '/x/A.PDF', type: SharedMediaType.FILE).isPdf,
        isTrue,
      );
      expect(
        SharedFile(
          value: '/x/a.txt',
          type: SharedMediaType.FILE,
          mimeType: 'text/plain',
        ).isPdf,
        isFalse,
      );
      expect(
        SharedFile(
          value: 'https://x.com/a.pdf',
          type: SharedMediaType.URL,
        ).isPdf,
        isFalse,
      );
    });
    test('calendar by mime type or extension', () {
      expect(
        SharedFile(
          value: '/x/a',
          type: SharedMediaType.FILE,
          mimeType: 'text/calendar; charset=utf-8',
        ).isCalendar,
        isTrue,
      );
      expect(
        SharedFile(
          value: '/x/invite.ics',
          type: SharedMediaType.FILE,
        ).isCalendar,
        isTrue,
      );
      expect(
        SharedFile(value: '/x/a.csv', type: SharedMediaType.FILE).isCalendar,
        isFalse,
      );
    });
    test('mailto, contact and isFile', () {
      expect(
        SharedFile(value: 'MAILTO:a@b.c', type: SharedMediaType.URL).isMailto,
        isTrue,
      );
      expect(
        SharedFile(value: 'https://a.b', type: SharedMediaType.URL).isMailto,
        isFalse,
      );
      expect(
        SharedFile(value: '/x/a.vcf', type: SharedMediaType.CONTACT).isContact,
        isTrue,
      );
      expect(
        SharedFile(value: '/x/a.png', type: SharedMediaType.IMAGE).isFile,
        isTrue,
      );
      expect(
        SharedFile(value: 'hi', type: SharedMediaType.TEXT).isFile,
        isFalse,
      );
      expect(
        SharedFile(value: 'https://a.b', type: SharedMediaType.URL).isFile,
        isFalse,
      );
    });
  });

  group('resolvedMimeType', () {
    test('is never null and keeps the reported mime type', () {
      expect(
        SharedFile(value: 'hi', type: SharedMediaType.TEXT).resolvedMimeType,
        'text/plain',
      );
      expect(
        SharedFile(
          value: 'https://a.b',
          type: SharedMediaType.URL,
        ).resolvedMimeType,
        'text/uri-list',
      );
      expect(
        SharedFile(
          value: '/x/a.pdf',
          type: SharedMediaType.FILE,
        ).resolvedMimeType,
        'application/pdf',
      );
      expect(
        SharedFile(value: '/x/a', type: SharedMediaType.FILE).resolvedMimeType,
        'application/octet-stream',
      );
      expect(
        SharedFile(value: '/x/a', type: SharedMediaType.IMAGE).resolvedMimeType,
        'image/*',
      );
      expect(
        SharedFile(
          value: '/x/a',
          type: SharedMediaType.FILE,
          mimeType: 'application/x-foo',
        ).resolvedMimeType,
        'application/x-foo',
      );
      expect(
        SharedFile(value: 'https://a.b', type: SharedMediaType.URL).mimeType,
        isNull,
      );
    });
  });

  group('isViewAction', () {
    test('defaults to false and is read from the platform json', () {
      expect(
        SharedFile(value: 'x', type: SharedMediaType.URL).isViewAction,
        isFalse,
      );
      expect(
        SharedFile.fromJson({'value': 'x', 'type': 1}).isViewAction,
        isFalse,
      );
      expect(
        SharedFile.fromJson({
          'value': 'x',
          'type': 1,
          'isViewAction': true,
        }).isViewAction,
        isTrue,
      );
      expect(
        SharedFile.fromJson({
          'value': 'x',
          'type': 1,
          'isViewAction': true,
        }).toMap()['isViewAction'],
        isTrue,
      );
    });
  });
}
