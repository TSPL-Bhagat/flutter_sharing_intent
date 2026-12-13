// Run from the root of your Flutter app:
//
//   dart run flutter_sharing_intent:setup            # Android + iOS
//   dart run flutter_sharing_intent:setup --dry-run  # show what would change
//
// Patches the files that can be changed safely from a script. The Share
// Extension target itself must still be created in Xcode (see the README);
// the script prints the remaining iOS steps.

import 'dart:io';

import 'package:flutter_sharing_intent/src/setup/setup_patcher.dart';

const _usage = '''
Usage: dart run flutter_sharing_intent:setup [options]

  --android        Only patch the Android manifest
  --ios            Only patch the iOS Info.plist
  --dry-run        Show the changes without writing any file
  --project <dir>  App root (default: current directory)
  -h, --help       Show this help
''';

int main(List<String> args) {
  var android = args.contains('--android');
  var ios = args.contains('--ios');
  if (!android && !ios) android = ios = true;
  final dryRun = args.contains('--dry-run');
  if (args.contains('-h') || args.contains('--help')) {
    stdout.write(_usage);
    return 0;
  }

  final projectFlag = args.indexOf('--project');
  final root = Directory(projectFlag >= 0 && projectFlag + 1 < args.length
      ? args[projectFlag + 1]
      : Directory.current.path);
  if (!File('${root.path}/pubspec.yaml').existsSync()) {
    stderr.writeln('No pubspec.yaml in ${root.path}. Run this from your Flutter app root.');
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
    stdout.writeln('''
iOS: remaining manual steps (Xcode must create the extension target):
  1. File > New > Target > Share Extension (name it e.g. "Share Extension").
  2. Add the "App Groups" capability to BOTH Runner and the extension, with the
     same group: group.<your app bundle id>.
  3. Make the extension's ShareViewController inherit FSIShareViewController.
  4. Link the plugin into the extension: select the extension target > General >
     Frameworks, Libraries, and Embedded Content > + > FlutterGeneratedPluginSwiftPackage
     (run `flutter pub get` first). CocoaPods apps use the Podfile block instead.
  5. Copy the extension's Info.plist keys from the README.''');
  }
  if (dryRun) stdout.writeln('\n(dry run: no files were written)');
  return failed ? 1 : 0;
}

/// Returns false when the file could not be patched automatically.
bool _patch(String label, File file, PatchResult Function(String) patcher, bool dryRun) {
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
