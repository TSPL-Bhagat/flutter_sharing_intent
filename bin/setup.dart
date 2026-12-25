// Run from the root of your Flutter app:
//
//   dart run flutter_sharing_intent:setup            # Android + iOS
//   dart run flutter_sharing_intent:setup --dry-run  # show what would change
//   dart run flutter_sharing_intent:setup --undo     # remove what the setup added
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
  --undo           Remove what this setup added and keep your other changes. Run it before
                   removing the plugin; works with --android, --ios, --no-extension, --dry-run
  --dry-run        Show the changes without writing any file
  --project <dir>  App root (default: current directory)
  -h, --help       Show this help
''';

// Dart ignores the value `main` returns, so the exit code has to be set explicitly.
Future<void> main(List<String> args) async => exitCode = await _run(args);

Future<int> _run(List<String> args) async {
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

  if (args.contains('--undo')) {
    return _undo(
      root,
      android: android,
      ios: ios,
      removeExtension: createExtension,
      dryRun: dryRun,
    );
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

/// Removes what the setup added. Returns the exit code.
Future<int> _undo(
  Directory root, {
  required bool android,
  required bool ios,
  required bool removeExtension,
  required bool dryRun,
}) async {
  var failed = false;
  if (android) {
    final manifest = File(
      '${root.path}/android/app/src/main/AndroidManifest.xml',
    );
    final backup = File('${manifest.path}.bak');
    failed |= !_patch(
      'Android',
      manifest,
      (xml) => unpatchAndroidManifest(
        xml,
        backup: backup.existsSync() ? backup.readAsStringSync() : null,
      ),
      dryRun,
      undo: true,
    );
  }
  if (ios) {
    var outcome = _Extension.done;
    if (removeExtension) {
      outcome = await _removeShareExtension('${root.path}/ios', dryRun);
    }
    final plist = File('${root.path}/ios/Runner/Info.plist');
    switch (outcome) {
      case _Extension.done:
        failed |= !_patch(
          'iOS',
          plist,
          unpatchIosInfoPlist,
          dryRun,
          undo: true,
        );
      case _Extension.kept:
        // That extension opens the app through the scheme, so removing it would break the extension.
        stdout.writeln(
          '\niOS: ${plist.path}\n'
          '  - Left the SharingMedia URL scheme, because your own Share Extension may use it.',
        );
      case _Extension.skipped:
        failed = true;
        stdout.writeln('''
iOS: remove the Share Extension in Xcode instead:
  1. Runner project > TARGETS > select the extension > press Delete; then delete its folder.
  2. Runner target > Signing & Capabilities > remove the App Group group.<your app bundle id>.
  3. Remove the extension's target from ios/Podfile, if the app has one.
  4. Run this command again to remove the URL scheme from Info.plist.''');
      case _Extension.failed:
        failed = true;
    }
  }
  if (dryRun) stdout.writeln('\n(dry run: no files were written)');
  return failed ? 1 : 0;
}

/// `kept`: there is an extension this setup did not create, and it was left as it is.
enum _Extension { done, skipped, failed, kept }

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
  return _runScript('create_share_extension.rb', [
    iosDir,
    name,
    if (dryRun) '--dry-run',
  ]);
}

/// Removes the Share Extension target that [_createShareExtension] made.
Future<_Extension> _removeShareExtension(String iosDir, bool dryRun) async {
  stdout.writeln('\niOS Share Extension: $iosDir');
  final project = File('$iosDir/Runner.xcodeproj/project.pbxproj');
  if (!project.existsSync()) {
    stdout.writeln(
      '  ! ios/Runner.xcodeproj not found (is this the app root?)',
    );
    return _Extension.failed;
  }
  // Checked here so an app without an extension does not need Ruby.
  if (!project.readAsStringSync().contains(
    'com.apple.product-type.app-extension',
  )) {
    stdout.writeln(
      '  - The project has no Share Extension: nothing to remove.',
    );
    return _Extension.done;
  }
  return _runScript('remove_share_extension.rb', [
    iosDir,
    if (dryRun) '--dry-run',
  ]);
}

/// Runs one of the Ruby scripts next to `setup_patcher.dart`.
Future<_Extension> _runScript(String fileName, List<String> args) async {
  final script = await Isolate.resolvePackageUri(
    Uri.parse('package:flutter_sharing_intent/src/setup/$fileName'),
  );
  if (script == null || !File.fromUri(script).existsSync()) {
    stdout.writeln(
      '  ! could not find the extension script inside the package',
    );
    return _Extension.skipped;
  }
  final ProcessResult result;
  try {
    result = await Process.run('ruby', [script.toFilePath(), ...args]);
  } on ProcessException {
    stdout.writeln(
      '  ! Ruby is not installed, so the extension cannot be changed automatically',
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
    case 4:
      return _Extension.kept;
    default:
      return _Extension.failed;
  }
}

/// Returns false when the file could not be patched automatically.
bool _patch(
  String label,
  File file,
  PatchResult Function(String) patcher,
  bool dryRun, {
  bool undo = false,
}) {
  stdout.writeln('\n$label: ${file.path}');
  if (!file.existsSync()) {
    stdout.writeln('  ! file not found (is this the app root?)');
    return false;
  }
  final result = patcher(file.readAsStringSync());
  for (final note in result.notes) {
    stdout.writeln('  ${result.ok ? '-' : '!'} $note');
  }
  if (result.changed && !dryRun && undo) {
    file.writeAsStringSync(result.content);
    // The setup's backup is only useful while it differs from the undone file.
    final backup = File('${file.path}.bak');
    if (backup.existsSync() && backup.readAsStringSync() == result.content) {
      backup.deleteSync();
      stdout.writeln('  saved (same as before the setup)');
    } else {
      stdout.writeln('  saved (your other changes were kept)');
    }
  } else if (result.changed && !dryRun) {
    // Keep a backup so the change is easy to review or undo.
    file.copySync('${file.path}.bak');
    file.writeAsStringSync(result.content);
    stdout.writeln('  saved (backup: ${file.path}.bak)');
  }
  return result.ok;
}
