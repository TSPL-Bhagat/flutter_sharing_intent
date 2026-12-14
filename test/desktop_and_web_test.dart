import 'dart:io';

import 'package:flutter_sharing_intent/flutter_sharing_intent.dart'
    hide FlutterSharingIntentDesktop;
import 'package:flutter_sharing_intent/flutter_sharing_intent_desktop.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent_platform_interface.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_sharing_intent/src/file_kind.dart';
import 'package:flutter_sharing_intent/src/web_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FileKind', () {
    test('classifies by mime type first, then by extension', () {
      expect(
        FileKind.typeOf('x.bin', mimeType: 'image/png'),
        SharedMediaType.IMAGE,
      );
      expect(FileKind.typeOf('clip.MP4'), SharedMediaType.VIDEO);
      expect(FileKind.typeOf('a.vcf'), SharedMediaType.CONTACT);
      expect(
        FileKind.typeOf('x', mimeType: 'text/x-vcard'),
        SharedMediaType.CONTACT,
      );
      expect(FileKind.typeOf('report.pdf'), SharedMediaType.FILE);
      expect(FileKind.mimeTypeOf('report.PDF'), 'application/pdf');
      expect(FileKind.mimeTypeOf('noextension'), isNull);
    });
  });

  group('web share target', () {
    Future<StoredShare?> none(String id) async => null;

    test('a link with a page title', () async {
      final items = await parseWebShare({
        'title': 'Example Domain',
        'url': 'https://example.com',
      }, loadStored: none);
      expect(items.single.value, 'https://example.com');
      expect(items.single.type, SharedMediaType.URL);
      expect(items.single.title, 'Example Domain');
    });

    test('Android Chrome puts the link in text', () async {
      final items = await parseWebShare({
        'text': 'https://example.com/a?b=1',
        'title': 'T',
      }, loadStored: none);
      expect(items.single.type, SharedMediaType.URL);
      expect(items.single.value, 'https://example.com/a?b=1');
    });

    test(
      'text and url together become two items; same text is not repeated',
      () async {
        final both = await parseWebShare({
          'text': 'look at this',
          'url': 'https://x.org',
        }, loadStored: none);
        expect(both.map((e) => e.type), [
          SharedMediaType.URL,
          SharedMediaType.TEXT,
        ]);
        final same = await parseWebShare({
          'text': 'https://x.org',
          'url': 'https://x.org',
        }, loadStored: none);
        expect(same, hasLength(1));
      },
    );

    test(
      'a page URL with only a title (or unrelated params) is not a share',
      () async {
        expect(
          await parseWebShare({'title': 'My page'}, loadStored: none),
          isEmpty,
        );
        expect(await parseWebShare({'tab': '2'}, loadStored: none), isEmpty);
        expect(await parseWebShare({}, loadStored: none), isEmpty);
      },
    );

    test(
      'files saved by the service worker are added, with the title',
      () async {
        final items = await parseWebShare(
          {'fsi-share': '123-abc', 'title': 'Photos'},
          loadStored: (id) async {
            expect(id, '123-abc');
            return StoredShare(
              files: [
                SharedFile(
                  value: 'blob:http://localhost/1',
                  name: 'a.png',
                  mimeType: 'image/png',
                  type: SharedMediaType.IMAGE,
                ),
              ],
            );
          },
        );
        expect(items.single.value, 'blob:http://localhost/1');
        expect(items.single.name, 'a.png');
        expect(items.single.title, 'Photos');
      },
    );

    test('a share id that is not a plain token is never looked up', () async {
      var looked = false;
      final items = await parseWebShare(
        {'fsi-share': '../../etc'},
        loadStored: (id) async {
          looked = true;
          return null;
        },
      );
      expect(looked, isFalse);
      expect(items, isEmpty);
    });
  });

  group('desktop launch arguments', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fsi_desktop'));
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'existing files and links become items; flags and unknown words are ignored',
      () {
        final photo = File('${dir.path}/photo.jpg')
          ..writeAsBytesSync([1, 2, 3]);
        final doc = File('${dir.path}/notes.pdf')..writeAsBytesSync([1]);
        final card = File('${dir.path}/ada.vcf')
          ..writeAsStringSync('BEGIN:VCARD\nEND:VCARD');
        final items = FlutterSharingIntentDesktop.parseArguments([
          '--flag',
          photo.path,
          'nonsense',
          doc.path,
          'https://example.com',
          card.path,
          '${dir.path}/missing.png',
          '',
        ]);
        expect(items.map((e) => e.type), [
          SharedMediaType.IMAGE,
          SharedMediaType.FILE,
          SharedMediaType.URL,
          SharedMediaType.CONTACT,
        ]);
        expect(items.first.mimeType, 'image/jpeg');
        expect(items[1].mimeType, 'application/pdf');
        expect(items[2].value, 'https://example.com');
      },
    );

    test('file:// arguments are accepted', () {
      final f = File('${dir.path}/a b.png')..writeAsBytesSync([1]);
      final items = FlutterSharingIntentDesktop.parseArguments([
        f.uri.toString(),
      ]);
      expect(items.single.value, f.absolute.path);
    });

    test(
      'arguments given before listening are returned once by getInitialSharing',
      () async {
        final f = File('${dir.path}/x.png')..writeAsBytesSync([1]);
        final platform = FlutterSharingIntentDesktop();
        platform.setLaunchArguments([f.path]);
        expect(await platform.getInitialSharing(), hasLength(1));
        expect(await platform.getInitialSharing(), isEmpty);
      },
    );

    test('arguments given while listening go to the stream', () async {
      final f = File('${dir.path}/x.png')..writeAsBytesSync([1]);
      final platform = FlutterSharingIntentDesktop();
      final future = platform.getMediaStream().first;
      platform.setLaunchArguments([f.path]);
      expect((await future).single.type, SharedMediaType.IMAGE);
    });

    test('handleLaunchArguments reaches the platform', () async {
      final f = File('${dir.path}/y.mp4')..writeAsBytesSync([1]);
      final original = FlutterSharingIntentPlatform.instance;
      addTearDown(() => FlutterSharingIntentPlatform.instance = original);
      FlutterSharingIntentPlatform.instance = FlutterSharingIntentDesktop();
      final sharing = FlutterSharingIntent.forTesting()
        ..handleLaunchArguments([f.path]);
      final files = await sharing.sharedFiles.first;
      expect(files.single.type, SharedMediaType.VIDEO);
    });
  });
}
