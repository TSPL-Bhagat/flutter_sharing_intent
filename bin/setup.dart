// Run from the root of your Flutter app:
//
//   dart run flutter_sharing_intent:setup            # Android + iOS
//   dart run flutter_sharing_intent:setup --dry-run  # show what would change
//
// Patches the files that can be changed safely from a script, and creates the iOS Share
// Extension target (with its App Group, embedding and plugin link) using the Ruby `xcodeproj`
// gem that CocoaPods installs. If that gem is not available, the script prints the Xcode steps.

import 'dart:io';
import 'dart:isolate';

import 'package:flutter_sharing_intent/src/setup/setup_patcher.dart';

const _usage = '''
Usage: dart run flutter_sharing_intent:setup [options]

  --android        Only patch the Android manifest
  --ios            Only patch the iOS Info.plist and create the Share Extension
  --no-extension   Do not create the iOS Share Extension target (patch Info.plist only)
  --extension-name <name>  Name of the iOS extension target (default: ShareExtension)
  --dry-run        Show the changes without writing any file
  --project <dir>  App root (default: current directory)
  -h, --help       Show this help
''';

Future<int> main(List<String> args) async {
  var android = args.contains('--android');
  var ios = args.contains('--ios');
  if (!android && !ios) android = ios = true;
  final dryRun = args.contains('--dry-run');
  final createExtension = !args.contains('--no-extension');
  final nameFlag = args.indexOf('--extension-name');
  final extensionName = nameFlag >= 0 && nameFlag + 1 < args.length
      ? args[nameFlag + 1]
      : 'ShareExtension';
  if (args.contains('-h') || args.contains('--help')) {
    stdout.write(_usage);
    return 0;
  }

  final projectFlag = args.indexOf('--project');
  final root = Directory(
    projectFlag >= 0 && projectFlag + 1 < args.length
        ? args[projectFlag + 1]
        : Directory.current.path,
  );
  if (!File('${root.path}/pubspec.yaml').existsSync()) {
    stderr.writeln(
      'No pubspec.yaml in ${root.path}. Run this from your Flutter app root.',
    );
    return 1;
  }

  var failed = false;
  if (android) {
    failed |= !_patch(
      'Android',
      File('${root.path}/android/app/src/main/AndroidManifest.xml'),
      patchAndroidManifest,
      dryRun,
    );
  }
  if (ios) {
    failed |= !_patch(
      'iOS',
      File('${root.path}/ios/Runner/Info.plist'),
      patchIosInfoPlist,
      dryRun,
    );
    var extensionDone = false;
    if (createExtension) {
      final outcome = await _createShareExtension(
        '${root.path}/ios',
        extensionName,
        dryRun,
      );
      extensionDone = outcome == _Extension.done;
      failed |= outcome == _Extension.failed;
    }
    // A dry run that would create the extension has already said so; do not claim it is done.
    final announce = !(dryRun && extensionDone);
    if (announce) {
      stdout.writeln(
        extensionDone
            ? '''
iOS: done. Open ios/Runner.xcworkspace once and check, for both Runner and $extensionName:
  Signing & Capabilities > Team is selected (the App Group group.<your app bundle id> is added for you).
  If the app uses CocoaPods, run `cd ios && pod install`.'''
            : '''
iOS: remaining manual steps (Xcode must create the extension target):
  1. File > New > Target > Share Extension (name it e.g. "Share Extension").
  2. Add the "App Groups" capability to BOTH Runner and the extension, with the
     same group: group.<your app bundle id>.
  3. Make the extension's ShareViewController inherit FSIShareViewController.
  4. Link the plugin into the extension: select the extension target > General >
     Frameworks, Libraries, and Embedded Content > + > FlutterGeneratedPluginSwiftPackage
     (run `flutter pub get` first). CocoaPods apps use the Podfile block instead.
  5. Copy the extension's Info.plist keys from the README.''',
      );
    }
  }
  if (dryRun) stdout.writeln('\n(dry run: no files were written)');
  return failed ? 1 : 0;
}

enum _Extension { done, skipped, failed }

/// Creates the Share Extension target with `create_share_extension.rb` (needs Ruby and the
/// `xcodeproj` gem, which CocoaPods installs). `skipped` means it could not run here and the
/// manual steps apply; `done` also covers "the project already has an extension".
Future<_Extension> _createShareExtension(
  String iosDir,
  String name,
  bool dryRun,
) async {
  stdout.writeln('\niOS Share Extension: $iosDir');
  if (!Directory('$iosDir/Runner.xcodeproj').existsSync()) {
    stdout.writeln(
      '  ! ios/Runner.xcodeproj not found (is this the app root?)',
    );
    return _Extension.failed;
  }
  final script = await Isolate.resolvePackageUri(
    Uri.parse(
      'package:flutter_sharing_intent/src/setup/create_share_extension.rb',
    ),
  );
  if (script == null || !File.fromUri(script).existsSync()) {
    stdout.writeln(
      '  ! could not find the extension script inside the package',
    );
    return _Extension.skipped;
  }
  final ProcessResult result;
  try {
    result = await Process.run('ruby', [
      script.toFilePath(),
      iosDir,
      name,
      if (dryRun) '--dry-run',
    ]);
  } on ProcessException {
    stdout.writeln(
      '  ! Ruby is not installed, so the extension cannot be created automatically',
    );
    return _Extension.skipped;
  }
  stdout.write(result.stdout);
  if (result.stderr.toString().isNotEmpty) stderr.write(result.stderr);
  switch (result.exitCode) {
    case 0:
      return _Extension.done;
    case 3:
      stdout.writeln(
        '  ! the Ruby gem "xcodeproj" is missing (install CocoaPods: `sudo gem install cocoapods`)',
      );
      return _Extension.skipped;
    default:
      return _Extension.failed;
  }
}

/// Returns false when the file could not be patched automatically.
bool _patch(
  String label,
  File file,
  PatchResult Function(String) patcher,
  bool dryRun,
) {
  stdout.writeln('\n$label: ${file.path}');
  if (!file.existsSync()) {
    stdout.writeln('  ! file not found (is this the app root?)');
    return false;
  }
  final result = patcher(file.readAsStringSync());
  for (final note in result.notes) {
    stdout.writeln('  ${result.ok ? '-' : '!'} $note');
  }
  if (result.changed && !dryRun) {
    // Keep a backup so the change is easy to review or undo.
    file.copySync('${file.path}.bak');
    file.writeAsStringSync(result.content);
    stdout.writeln('  saved (backup: ${file.path}.bak)');
  }
  return result.ok;
}
