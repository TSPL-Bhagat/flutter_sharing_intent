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
}
