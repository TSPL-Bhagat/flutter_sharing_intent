import 'package:flutter_sharing_intent/src/setup/setup_patcher.dart';
import 'package:flutter_test/flutter_test.dart';

// What `flutter create` generates.
const _defaultManifest = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="demo"
        android:name="\${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:theme="@style/LaunchTheme"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
              android:name="io.flutter.embedding.android.NormalTheme"
              android:resource="@style/NormalTheme"
              />
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
</manifest>
''';

const _defaultPlist = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>demo</string>
\t<key>LSRequiresIPhoneOS</key>
\t<true/>
</dict>
</plist>
''';

void main() {
  group('patchAndroidManifest', () {
    test('adds the filter and switches singleTop to singleTask', () {
      final r = patchAndroidManifest(_defaultManifest);

      expect(r.ok, isTrue);
      expect(r.changed, isTrue);
      expect(r.content, contains('android:launchMode="singleTask"'));
      expect(r.content, isNot(contains('singleTop')));
      expect(r.content, contains('android.intent.action.SEND"'));
      expect(r.content, contains('android.intent.action.SEND_MULTIPLE'));
      expect(r.content, contains('<data android:mimeType="*/*" />'));
      // The launcher filter and everything else is untouched.
      expect(r.content, contains('android.intent.action.MAIN'));
      expect(r.content, contains('android:name="flutterEmbedding"'));
    });

    test('adds launchMode when it is missing', () {
      final r = patchAndroidManifest(
        _defaultManifest.replaceAll(
          '            android:launchMode="singleTop"\n',
          '',
        ),
      );
      expect(r.content, contains('android:launchMode="singleTask"'));
    });

    test('is idempotent', () {
      final once = patchAndroidManifest(_defaultManifest);
      final twice = patchAndroidManifest(once.content);

      expect(twice.changed, isFalse);
      expect(twice.content, once.content);
      expect(
        'android.intent.action.SEND"'.allMatches(twice.content),
        hasLength(1),
      );
    });

    test('keeps an existing SEND filter and only fixes launchMode', () {
      final custom = _defaultManifest.replaceFirst('</activity>', '''
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="image/*" />
            </intent-filter>
        </activity>''');
      final r = patchAndroidManifest(custom);

      expect(r.content, contains('image/*'));
      expect(r.content, isNot(contains('*/*"')));
      expect(r.content, contains('singleTask'));
    });

    test('produces well-formed output that keeps the activity intact', () {
      final r = patchAndroidManifest(_defaultManifest);
      expect('<activity'.allMatches(r.content), hasLength(1));
      expect('</activity>'.allMatches(r.content), hasLength(1));
      expect('<intent-filter>'.allMatches(r.content), hasLength(2));
      expect('</intent-filter>'.allMatches(r.content), hasLength(2));
    });

    test('reports a manual step when there is no launcher activity', () {
      final r = patchAndroidManifest('<manifest><application/></manifest>');
      expect(r.ok, isFalse);
      expect(r.changed, isFalse);
    });

    test('preserves CRLF line endings', () {
      final r = patchAndroidManifest(_defaultManifest.replaceAll('\n', '\r\n'));
      expect(r.content, isNot(matches(RegExp(r'[^\r]\n'))));
    });
  });

  group('patchIosInfoPlist', () {
    test('adds CFBundleURLTypes when absent, using the file indentation', () {
      final r = patchIosInfoPlist(_defaultPlist);

      expect(r.ok, isTrue);
      expect(r.changed, isTrue);
      expect(r.content, contains('<key>CFBundleURLTypes</key>'));
      expect(r.content, contains(r'SharingMedia-$(PRODUCT_BUNDLE_IDENTIFIER)'));
      expect(r.content, contains('\t<key>CFBundleURLTypes</key>'));
      expect(r.content.trimRight(), endsWith('</plist>'));
    });

    test('appends to an existing CFBundleURLTypes array', () {
      const existing = '''
<plist version="1.0">
<dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>myapp</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
''';
      final r = patchIosInfoPlist(existing);

      expect(r.changed, isTrue);
      expect(r.content, contains('<string>myapp</string>'));
      expect(r.content, contains('SharingMedia-'));
      expect('<key>CFBundleURLTypes</key>'.allMatches(r.content), hasLength(1));
    });

    test('is idempotent', () {
      final once = patchIosInfoPlist(_defaultPlist);
      final twice = patchIosInfoPlist(once.content);
      expect(twice.changed, isFalse);
      expect('SharingMedia-'.allMatches(twice.content), hasLength(1));
    });

    test('rejects a file that is not a plist', () {
      final r = patchIosInfoPlist('not a plist');
      expect(r.ok, isFalse);
      expect(r.changed, isFalse);
    });
  });

  group('unpatchAndroidManifest', () {
    PatchResult undo(String xml, {String? backup = _defaultManifest}) =>
        unpatchAndroidManifest(xml, backup: backup);
    final patched = patchAndroidManifest(_defaultManifest).content;

    test('gives back exactly the original file', () {
      final r = undo(patched);
      expect(r.ok, isTrue);
      expect(r.changed, isTrue);
      expect(r.content, _defaultManifest);
    });

    test('gives back the original with CRLF line endings', () {
      final original = _defaultManifest.replaceAll('\n', '\r\n');
      final r = undo(patchAndroidManifest(original).content, backup: original);
      expect(r.content, original);
    });

    test('removes a launchMode the setup had added', () {
      final original = _defaultManifest.replaceAll(
        '            android:launchMode="singleTop"\n',
        '',
      );
      final r = undo(patchAndroidManifest(original).content, backup: original);
      expect(r.content, original);
    });

    test(
      'removes the filter when its types were edited, keeps other edits',
      () {
        final edited = patched
            .replaceFirst('"*/*"', '"image/*"')
            .replaceFirst('android:label="demo"', 'android:label="Edited"');
        final r = undo(edited);
        expect(r.content, _defaultManifest.replaceFirst('"demo"', '"Edited"'));
      },
    );

    test(
      'leaves a filter that got other actions and asks for a manual edit',
      () {
        final edited = patched.replaceFirst(
          '<action android:name="android.intent.action.SEND" />',
          '<action android:name="android.intent.action.SEND" />\n'
              '<action android:name="android.intent.action.VIEW" />',
        );
        final r = undo(edited);
        expect(r.ok, isFalse);
        expect(r.changed, isFalse);
        expect(r.notes.join(), contains('android.intent.action.VIEW'));
      },
    );

    test('leaves a SEND filter that is not from the setup', () {
      final own = patched.replaceFirst(
        'flutter_sharing_intent: receive shared',
        'mine:',
      );
      final r = undo(own);
      expect(r.changed, isFalse);
      expect(r.notes.join(), contains('not added by this setup'));
    });

    test('restores launchMode when the setup changed nothing else', () {
      final original = _defaultManifest.replaceFirst('</activity>', '''
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
            </intent-filter>
        </activity>''');
      final r = undo(patchAndroidManifest(original).content, backup: original);
      expect(r.content, original);
    });

    test('keeps singleTask and says so when there is no backup', () {
      final r = undo(patched, backup: null);
      expect(r.content, contains('singleTask'));
      expect(r.content, isNot(contains('android.intent.action.SEND')));
      expect(r.notes.join(), contains('no backup'));
    });

    test('changes nothing the second time', () {
      expect(undo(_defaultManifest).changed, isFalse);
    });

    test('points out share targets the user added', () {
      final r = undo(
        patched.replaceFirst(
          '</application>',
          '<activity android:name="com.techind.flutter_sharing_intent.SilentShareActivity"/></application>',
        ),
      );
      expect(r.notes.join(), contains('remove that by hand'));
    });
  });

  group('unpatchIosInfoPlist', () {
    test('gives back exactly the original file', () {
      final r = unpatchIosInfoPlist(patchIosInfoPlist(_defaultPlist).content);
      expect(r.ok, isTrue);
      expect(r.content, _defaultPlist);
    });

    test('gives back the original with CRLF line endings', () {
      final original = _defaultPlist.replaceAll('\n', '\r\n');
      final r = unpatchIosInfoPlist(patchIosInfoPlist(original).content);
      expect(r.content, original);
    });

    test('keeps the URL types of the app', () {
      const original = '''
<plist version="1.0">
<dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>myapp</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
''';
      final r = unpatchIosInfoPlist(patchIosInfoPlist(original).content);
      expect(r.content, original);
    });

    test('leaves an edited URL type and asks for a manual edit', () {
      final edited = patchIosInfoPlist(_defaultPlist).content.replaceFirst(
        RegExp(r'<string>SharingMedia-'),
        '<string>other</string><string>SharingMedia-',
      );
      final r = unpatchIosInfoPlist(edited);
      expect(r.ok, isFalse);
      expect(r.changed, isFalse);
    });

    test('changes nothing the second time', () {
      expect(unpatchIosInfoPlist(_defaultPlist).changed, isFalse);
    });
  });
}
