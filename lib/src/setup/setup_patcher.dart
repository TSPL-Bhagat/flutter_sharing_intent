// Pure-Dart text patchers used by `dart run flutter_sharing_intent:setup`.
//
// They deliberately avoid any Flutter import so the setup script runs under
// plain `dart run`, and they never rewrite more than they have to: every patch
// is idempotent and returns [PatchResult.changed] == false when the file
// already has what the plugin needs.

/// Outcome of patching one file.
class PatchResult {
  const PatchResult(
    this.content,
    this.notes, {
    this.changed = false,
    this.ok = true,
  });

  /// The (possibly unchanged) file content.
  final String content;

  /// Human readable lines describing what was done or why nothing was done.
  final List<String> notes;

  /// Whether [content] differs from the input.
  final bool changed;

  /// False when the file could not be patched and needs a manual edit.
  final bool ok;
}

const String _androidMarker = 'flutter_sharing_intent';

final _launchModeAttribute = RegExp(r'android:launchMode\s*=\s*"([^"]*)"');

/// The `<activity>` with the MAIN action. Activities never nest, so a non-greedy match finds each one.
RegExpMatch? _launcherActivity(String xml) =>
    RegExp(r'<activity\b[\s\S]*?</activity>')
        .allMatches(xml)
        .where((m) => m.group(0)!.contains('android.intent.action.MAIN'))
        .firstOrNull;

/// Adds the share intent filter to the launcher activity of an
/// `AndroidManifest.xml` and makes sure its `launchMode` is `singleTask`.
PatchResult patchAndroidManifest(String xml) {
  final nl = xml.contains('\r\n') ? '\r\n' : '\n';
  final notes = <String>[];

  final activity = _launcherActivity(xml);
  if (activity == null) {
    return PatchResult(xml, [
      'Could not find the launcher activity (the one with the MAIN action).',
    ], ok: false);
  }

  var block = activity.group(0)!;
  final original = block;

  // --- launchMode -----------------------------------------------------------
  final openTagEnd = block.indexOf('>');
  var openTag = block.substring(0, openTagEnd);
  final launchMode = _launchModeAttribute.firstMatch(openTag);
  if (launchMode == null) {
    openTag = openTag.replaceFirst(
      '<activity',
      '<activity android:launchMode="singleTask"',
    );
    notes.add('Set android:launchMode="singleTask" on the launcher activity.');
  } else if (launchMode.group(1) != 'singleTask') {
    openTag = openTag.replaceRange(
      launchMode.start,
      launchMode.end,
      'android:launchMode="singleTask"',
    );
    notes.add(
      'Changed android:launchMode from "${launchMode.group(1)}" to "singleTask" '
      '(needed so a share reaches the running app instead of opening a second copy).',
    );
  } else {
    notes.add('launchMode is already singleTask.');
  }
  block = openTag + block.substring(openTagEnd);

  // --- intent filter --------------------------------------------------------
  if (block.contains('android.intent.action.SEND')) {
    notes.add('A SEND intent filter already exists; left it as it is.');
  } else {
    final closeIdx = block.lastIndexOf('</activity>');
    final lineStart = block.lastIndexOf('\n', closeIdx) + 1;
    final activityLineStart = xml.lastIndexOf('\n', activity.start) + 1;
    final activityIndent = xml.substring(activityLineStart, activity.start);
    final indent = RegExp(r'^[ \t]*$').hasMatch(activityIndent)
        ? activityIndent
        : '';
    final child = '$indent    ';
    final snippet = <String>[
      '$child<!-- $_androidMarker: receive shared text, URLs, images, videos and any file.',
      '$child     Replace */* with e.g. image/* or text/plain to accept fewer types. -->',
      '$child<intent-filter>',
      '$child    <action android:name="android.intent.action.SEND" />',
      '$child    <action android:name="android.intent.action.SEND_MULTIPLE" />',
      '$child    <category android:name="android.intent.category.DEFAULT" />',
      '$child    <data android:mimeType="*/*" />',
      '$child</intent-filter>',
    ].join(nl);

    final beforeClose = block.substring(lineStart, closeIdx);
    block = beforeClose.trim().isEmpty
        ? '${block.substring(0, lineStart)}$snippet$nl${block.substring(lineStart)}'
        : '${block.substring(0, closeIdx)}$nl$snippet$nl$indent${block.substring(closeIdx)}';
    notes.add('Added the SEND / SEND_MULTIPLE intent filter (*/*).');
  }

  if (block == original) {
    return PatchResult(xml, notes);
  }
  return PatchResult(
    xml.replaceRange(activity.start, activity.end, block),
    notes,
    changed: true,
  );
}

/// Undoes [patchAndroidManifest]: removes the intent filter that follows the
/// setup's comment (also when its types were edited since) and puts back the
/// `launchMode` found in [backup], the copy of the manifest made by the setup.
PatchResult unpatchAndroidManifest(String xml, {String? backup}) {
  final notes = <String>[];
  var content = xml;
  var ok = true;

  final filter = RegExp(
    '[ \\t]*<!-- $_androidMarker: receive shared text(?:(?!-->)[\\s\\S])*-->'
    r'\s*<intent-filter\b(?:(?!</intent-filter>)[\s\S])*</intent-filter>[ \t]*(?:\r?\n)?',
  ).firstMatch(xml);
  // Actions the setup did not write mean the filter now does something else as well.
  final otherAction = filter == null
      ? null
      : RegExp(r'<action\s+android:name\s*=\s*"([^"]*)"')
            .allMatches(filter.group(0)!)
            .map((m) => m.group(1)!)
            .where(
              (a) =>
                  a != 'android.intent.action.SEND' &&
                  a != 'android.intent.action.SEND_MULTIPLE',
            )
            .firstOrNull;
  if (otherAction != null) {
    notes.add(
      'The sharing intent filter was edited and also handles $otherAction; remove it by hand.',
    );
    ok = false;
  } else if (filter != null) {
    content = content.replaceRange(filter.start, filter.end, '');
    notes.add('Removed the SEND / SEND_MULTIPLE intent filter.');
  } else if (xml.contains('android.intent.action.SEND"')) {
    notes.add('Left the SEND intent filter: it was not added by this setup.');
  } else {
    notes.add('There is no sharing intent filter to remove.');
  }

  // --- launchMode -----------------------------------------------------------
  // The setup changed it only together with the filter, or on its own when the
  // app already had a SEND filter (which the backup then shows).
  final setupRan =
      content != xml ||
      (backup != null && backup.contains('android.intent.action.SEND"'));
  final activity = _launcherActivity(content);
  if (ok && setupRan && activity != null) {
    final block = activity.group(0)!;
    final openTag = block.substring(0, block.indexOf('>'));
    final current = _launchModeAttribute.firstMatch(openTag);
    final before = backup == null ? null : _launcherActivity(backup)?.group(0)!;
    if (current?.group(1) == 'singleTask') {
      if (before == null) {
        notes.add(
          'Left android:launchMode="singleTask": there is no backup that says what it was before.',
        );
      } else {
        final old = _launchModeAttribute.firstMatch(
          before.substring(0, before.indexOf('>')),
        );
        if (old == null) {
          content = content.replaceRange(
            activity.start,
            activity.start + openTag.length,
            openTag.replaceFirst(
              RegExp(r'\s+android:launchMode\s*=\s*"singleTask"'),
              '',
            ),
          );
          notes.add('Removed android:launchMode from the launcher activity.');
        } else if (old.group(1) != 'singleTask') {
          content = content.replaceRange(
            activity.start + current!.start,
            activity.start + current.end,
            old.group(0)!,
          );
          notes.add('Changed android:launchMode back to "${old.group(1)}".');
        }
      }
    }
  }

  if (content.contains('com.techind.flutter_sharing_intent')) {
    notes.add(
      'The manifest still mentions com.techind.flutter_sharing_intent (a share target or an option '
      'you added); remove that by hand before removing the plugin.',
    );
  }
  return PatchResult(content, notes, changed: content != xml, ok: ok);
}

const String _iosScheme = 'SharingMedia-\$(PRODUCT_BUNDLE_IDENTIFIER)';

/// Registers the `SharingMedia-<bundle id>` URL scheme in the host app's
/// `Info.plist`. The Share Extension opens the app through that scheme.
PatchResult patchIosInfoPlist(String plist) {
  if (plist.contains('SharingMedia-')) {
    return PatchResult(plist, [
      'The SharingMedia URL scheme is already registered.',
    ]);
  }
  final nl = plist.contains('\r\n') ? '\r\n' : '\n';
  final unit = plist.contains('\n\t<key>') ? '\t' : '    ';

  // Re-indents [lines] (written with 0-based nesting) to `base` + nesting.
  String render(String base, List<List<Object>> lines) =>
      lines.map((l) => '$base${unit * (l[0] as int)}${l[1]}').join(nl);

  final urlTypeDict = <List<Object>>[
    [0, '<dict>'],
    [1, '<key>CFBundleTypeRole</key>'],
    [1, '<string>Editor</string>'],
    [1, '<key>CFBundleURLSchemes</key>'],
    [1, '<array>'],
    [2, '<string>$_iosScheme</string>'],
    [1, '</array>'],
    [0, '</dict>'],
  ];

  final keyIdx = plist.indexOf('<key>CFBundleURLTypes</key>');
  if (keyIdx >= 0) {
    // Add one more entry to the existing array.
    final rest = plist.substring(keyIdx);
    final emptyArray = RegExp(r'<array\s*/>').firstMatch(rest);
    final openArray = RegExp(r'<array>').firstMatch(rest);
    final lineStart = plist.lastIndexOf('\n', keyIdx) + 1;
    final keyIndent = plist.substring(lineStart, keyIdx);
    final base = RegExp(r'^[ \t]*$').hasMatch(keyIndent) ? keyIndent : '';

    if (emptyArray != null &&
        (openArray == null || emptyArray.start < openArray.start)) {
      final at = keyIdx + emptyArray.start;
      final body = render('$base$unit', urlTypeDict);
      return PatchResult(
        plist.replaceRange(
          at,
          keyIdx + emptyArray.end,
          '<array>$nl$body$nl$base</array>',
        ),
        ['Added the SharingMedia URL scheme to CFBundleURLTypes.'],
        changed: true,
      );
    }
    if (openArray == null) {
      return PatchResult(plist, [
        'CFBundleURLTypes is not an array; add the URL scheme manually.',
      ], ok: false);
    }
    final insertAt = keyIdx + openArray.end;
    final body = render('$base$unit', urlTypeDict);
    return PatchResult(
      '${plist.substring(0, insertAt)}$nl$body${plist.substring(insertAt)}',
      ['Added the SharingMedia URL scheme to CFBundleURLTypes.'],
      changed: true,
    );
  }

  // No URL types yet: add the whole key before the root </dict>.
  final rootClose = plist.lastIndexOf('</dict>');
  if (rootClose < 0 || !plist.substring(rootClose).contains('</plist>')) {
    return PatchResult(plist, [
      'Unrecognised Info.plist layout; add CFBundleURLTypes manually.',
    ], ok: false);
  }
  final lineStart = plist.lastIndexOf('\n', rootClose) + 1;
  final closeIndent = plist.substring(lineStart, rootClose);
  final base = RegExp(r'^[ \t]*$').hasMatch(closeIndent)
      ? '$closeIndent$unit'
      : unit;
  final block = render(base, [
    [0, '<key>CFBundleURLTypes</key>'],
    [0, '<array>'],
    ...urlTypeDict.map((l) => [(l[0] as int) + 1, l[1]]),
    [0, '</array>'],
  ]);
  final insertAt = RegExp(r'^[ \t]*$').hasMatch(closeIndent)
      ? lineStart
      : rootClose;
  final text = insertAt == lineStart ? '$block$nl' : '$nl$block$nl';
  return PatchResult(plist.replaceRange(insertAt, insertAt, text), [
    'Added the SharingMedia URL scheme (CFBundleURLTypes).',
  ], changed: true);
}

/// Undoes [patchIosInfoPlist]: removes the `SharingMedia-…` URL type, and
/// `CFBundleURLTypes` itself when nothing else is left in it.
PatchResult unpatchIosInfoPlist(String plist) {
  if (!plist.contains('SharingMedia-')) {
    return PatchResult(plist, [
      'The SharingMedia URL scheme is not registered: nothing to remove.',
    ]);
  }
  final urlType = RegExp(
    r'(?:\r?\n)?[ \t]*<dict>\s*<key>CFBundleTypeRole</key>\s*<string>Editor</string>'
    r'\s*<key>CFBundleURLSchemes</key>\s*<array>\s*<string>'
    '${RegExp.escape(_iosScheme)}'
    r'</string>\s*</array>\s*</dict>',
  ).firstMatch(plist);
  if (urlType == null) {
    return PatchResult(plist, [
      'The SharingMedia URL type was edited; remove it from CFBundleURLTypes by hand.',
    ], ok: false);
  }
  final content = plist
      .replaceRange(urlType.start, urlType.end, '')
      .replaceFirst(
        RegExp(
          r'[ \t]*<key>CFBundleURLTypes</key>\s*<array>\s*</array>[ \t]*(?:\r?\n)?',
        ),
        '',
      );
  return PatchResult(content, [
    'Removed the SharingMedia URL scheme.',
  ], changed: true);
}
