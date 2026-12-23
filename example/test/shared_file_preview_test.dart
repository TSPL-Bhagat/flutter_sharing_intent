import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_sharing_intent_example/shared_file_preview.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(SharedFile file) =>
    MaterialApp(home: Scaffold(body: SharedFilePreview(file: file)));

void main() {
  testWidgets('shows shared text', (tester) async {
    await tester.pumpWidget(
        _wrap(SharedFile(value: 'hello world', type: SharedMediaType.TEXT)));
    expect(find.text('hello world'), findsOneWidget);
  });

  testWidgets('shows a file name, type and size', (tester) async {
    final dir = Directory.systemTemp.createTempSync('fsi_preview');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/report.pdf')
      ..writeAsBytesSync(List.filled(2048, 1));
    await tester.pumpWidget(_wrap(SharedFile(
        value: file.path,
        type: SharedMediaType.FILE,
        mimeType: 'application/pdf')));
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('application/pdf · 2.0 KB'), findsOneWidget);
  });

  testWidgets('shows a video thumbnail slot with its duration', (tester) async {
    await tester.pumpWidget(_wrap(SharedFile(
        value: '/missing/clip.mp4',
        thumbnail: '/missing/clip.jpg',
        duration: 83000,
        type: SharedMediaType.VIDEO)));
    expect(find.text('1:23'), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
  });

  testWidgets('an unreadable image falls back to a file row', (tester) async {
    await tester.pumpWidget(_wrap(
        SharedFile(value: '/missing/photo.jpg', type: SharedMediaType.IMAGE)));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a shared link shows its page title', (tester) async {
    await tester.pumpWidget(_wrap(SharedFile(
        value: 'https://example.com',
        type: SharedMediaType.URL,
        title: 'Example Domain')));
    expect(find.text('https://example.com'), findsOneWidget);
    expect(find.text('Example Domain'), findsOneWidget);
  });

  testWidgets('target and media id are shown when present', (tester) async {
    await tester.pumpWidget(_wrap(SharedFile(
        value: 'hello',
        type: SharedMediaType.TEXT,
        target: 'notes',
        mediaId: '42')));
    expect(find.text('target: notes · media id: 42'), findsOneWidget);
  });

  testWidgets('a shared contact shows name, phone and email', (tester) async {
    final dir = Directory.systemTemp.createTempSync('fsi_contact_preview');
    addTearDown(() => dir.deleteSync(recursive: true));
    final vcf = File('${dir.path}/ada.vcf')
      ..writeAsStringSync(
          'BEGIN:VCARD\nVERSION:3.0\nFN:Ada Lovelace\nORG:Analytical Engines\n'
          'TEL;TYPE=CELL:+44 20 7946 0000\nEMAIL:ada@example.com\nEND:VCARD\n');
    // Real file I/O: it only completes outside the test's fake clock.
    await tester.runAsync(() async {
      await tester.pumpWidget(
          _wrap(SharedFile(value: vcf.path, type: SharedMediaType.CONTACT)));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.textContaining('+44 20 7946 0000 (cell)'), findsOneWidget);
    expect(find.textContaining('ada@example.com'), findsOneWidget);
  });

  test('formatters', () {
    expect(formatDuration(3723000), '1:02:03');
    expect(formatDuration(5000), '0:05');
    expect(formatSize(512), '512 B');
    expect(formatSize(5 * 1024 * 1024), '5.0 MB');
    expect(fileNameOf('/a/b/c.txt'), 'c.txt');
  });
}
