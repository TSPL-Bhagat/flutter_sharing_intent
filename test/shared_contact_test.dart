import 'dart:io';

import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SharedContact.parseVCards', () {
    test('vCard 3.0 with labels, escapes and a group prefix', () {
      const vcf =
          'BEGIN:VCARD\r\n'
          'VERSION:3.0\r\n'
          'N:Singh;Bhagat;;;\r\n'
          'FN:Bhagat Singh\r\n'
          'ORG:Tech\\, Ind;Mobile\r\n'
          'TITLE:Developer\r\n'
          'item1.TEL;TYPE=CELL,VOICE:+91 98765 43210\r\n'
          'TEL;TYPE=WORK:+1 555 0100\r\n'
          'EMAIL;TYPE=INTERNET,HOME:bhagat@example.com\r\n'
          'ADR;TYPE=HOME:;;1 Main St;Pune;MH;411001;India\r\n'
          'NOTE:line one\\nline two\r\n'
          'END:VCARD\r\n';
      final c = SharedContact.parseVCards(vcf).single;
      expect(c.displayName, 'Bhagat Singh');
      expect(c.givenName, 'Bhagat');
      expect(c.familyName, 'Singh');
      expect(c.organization, 'Tech, Ind, Mobile');
      expect(c.jobTitle, 'Developer');
      expect(c.phones, [
        const SharedContactValue('+91 98765 43210', label: 'cell'),
        const SharedContactValue('+1 555 0100', label: 'work'),
      ]);
      expect(
        c.emails.single,
        const SharedContactValue('bhagat@example.com', label: 'home'),
      );
      expect(c.addresses.single.value, '1 Main St, Pune, MH, 411001, India');
      expect(c.note, 'line one\nline two');
    });

    test('vCard 2.1 bare type parameters and folded lines', () {
      const vcf =
          'BEGIN:VCARD\n'
          'VERSION:2.1\n'
          'N:Doe;Jane\n'
          'TEL;CELL;PREF:123456\n'
          'EMAIL;WORK:jane@exam\n'
          ' ple.com\n'
          'END:VCARD\n';
      final c = SharedContact.parseVCards(vcf).single;
      // No FN: the display name is built from N.
      expect(c.displayName, 'Jane Doe');
      expect(c.phones.single.value, '123456');
      expect(c.phones.single.label, 'cell');
      expect(c.emails.single.value, 'jane@example.com');
    });

    test('quoted-printable UTF-8 value with a soft line break', () {
      const vcf =
          'BEGIN:VCARD\n'
          'VERSION:2.1\n'
          'FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=4A=C3=BCr=\n'
          'gen\n'
          'END:VCARD\n';
      expect(SharedContact.parseVCards(vcf).single.displayName, 'Jürgen');
    });

    test('several cards in one file, and tel:/mailto: prefixes', () {
      const vcf =
          'BEGIN:VCARD\nVERSION:4.0\nFN:A\nTEL;VALUE=uri:tel:+111\nEND:VCARD\n'
          'BEGIN:VCARD\nVERSION:4.0\nFN:B\nEMAIL:mailto:b@x.org\nEND:VCARD\n';
      final cards = SharedContact.parseVCards(vcf);
      expect(cards.map((c) => c.displayName), ['A', 'B']);
      expect(cards[0].phones.single.value, '+111');
      expect(cards[1].emails.single.value, 'b@x.org');
    });

    test('garbage and truncated input never throw', () {
      expect(SharedContact.parseVCards(''), isEmpty);
      expect(SharedContact.parseVCards('hello world'), isEmpty);
      expect(SharedContact.parseVCards('BEGIN:VCARD\nFN:No end'), isEmpty);
      expect(
        SharedContact.parseVCards('END:VCARD\nFN:x\nBEGIN:VCARD\n'),
        isEmpty,
      );
    });
  });

  group('SharedFile contact + new fields', () {
    test('fromJson / toMap carry title, mediaId and target', () {
      final f = SharedFile.fromJson({
        'value': 'https://example.com',
        'type': 1,
        'title': 'Example Domain',
        'mediaId': 1000012345, // native may send a number
        'target': 'notes',
      });
      expect(f.title, 'Example Domain');
      expect(f.mediaId, '1000012345');
      expect(f.target, 'notes');
      final again = SharedFile.fromJson(f.toMap());
      expect(again.title, 'Example Domain');
      expect(again.mediaId, '1000012345');
      expect(again.target, 'notes');
    });

    test('older native payloads without the new keys still parse', () {
      final f = SharedFile.fromJson({'value': '/a/b.png', 'type': 2});
      expect(f.title, isNull);
      expect(f.mediaId, isNull);
      expect(f.target, isNull);
      expect(f.type, SharedMediaType.IMAGE);
    });

    test('type index 7 is CONTACT and unknown indexes stay OTHER', () {
      expect(
        SharedFile.fromJson({'value': 'x', 'type': 7}).type,
        SharedMediaType.CONTACT,
      );
      expect(
        SharedFile.fromJson({'value': 'x', 'type': 99}).type,
        SharedMediaType.OTHER,
      );
    });

    test(
      'readContacts reads the vcf file, and is empty for other types',
      () async {
        final dir = await Directory.systemTemp.createTemp('fsi_contact');
        addTearDown(() => dir.delete(recursive: true));
        final vcf = File('${dir.path}/c.vcf')
          ..writeAsStringSync(
            'BEGIN:VCARD\nVERSION:3.0\nFN:Ada Lovelace\nTEL:42\nEND:VCARD\n',
          );

        final contact = SharedFile(
          value: vcf.path,
          type: SharedMediaType.CONTACT,
        );
        expect(
          (await contact.readContacts()).single.displayName,
          'Ada Lovelace',
        );

        expect(
          await SharedFile(
            value: vcf.path,
            type: SharedMediaType.FILE,
          ).readContacts(),
          isEmpty,
        );
        expect(
          await SharedFile(
            value: '${dir.path}/missing.vcf',
            type: SharedMediaType.CONTACT,
          ).readContacts(),
          isEmpty,
        );
      },
    );
  });
}
