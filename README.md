# flutter_sharing_intent
[![pub package](https://img.shields.io/pub/v/flutter_sharing_intent.svg)](https://pub.dev/packages/flutter_sharing_intent)

A flutter plugin that allow flutter apps to receive photos, videos, text, urls or any other file types from another app.

## Features

- It's allow to share image, text, video, urls and file from other app to flutter app.
- It's allow to share multiple image, multiple video and multiple file from other app to flutter app.
- Contacts (vCard), with the name, phones and emails already parsed.
- The page title that comes with a shared link, and the media-library id of a shared photo (Android).
- Several share targets in one app, and a target that saves the content **without opening the app**.
- Android, iOS, **web** (installed PWA), **macOS**, **Windows** and **Linux**.
## Documentation

| Guide | What is inside |
| --- | --- |
| [Android setup](doc/android.md) | The intent filter, plus optional: only some types, app links and `tel:`, "Open with", `mailto:` / `sms:` |
| [iOS setup](doc/ios.md) | Share Extension, App Group, URL scheme, UIScene, contacts and "Open in", CocoaPods |
| [Share targets and silent share](doc/share-targets.md) | Several share-sheet entries, and saving a share without opening the app |
| [Web, macOS, Windows and Linux](doc/web-and-desktop.md) | Web Share Target, files opened with the app, launch arguments |
| [Full example](doc/full-example.md) | A complete app using every part of the API |
| [Troubleshooting](doc/troubleshooting.md) | Build errors and "my app is not in the share sheet" |

## Try it without building (Android)

<details>
<summary><b>Download the example APK and see it work in a minute</b></summary>

Install the example app on an Android phone to see what the plugin delivers, without running anything:

**[Download flutter_sharing_intent_example.apk](https://github.com/TSPL-Bhagat/flutter_sharing_intent/releases/latest/download/flutter_sharing_intent_example.apk)**
(Android 5.0+, about 48 MB, signed with a debug key, so Android asks you to allow installs from your
browser or file manager.)

1. Open the downloaded file and install it.
2. In another app (Chrome, Photos, Files, Contacts, Gmail…) tap **Share** and pick
   **flutter_sharing_intent_example**. The example app opens and shows each item with its `type`,
   `mimeType`, page title, and more.
3. Try the other two entries it adds to the share sheet: **Send to Notes** (shows `target: notes`) and
   **Save for later** (saves the content without opening the app; open the example app afterwards to see it).

On iOS, build the example from source (it needs your own App Group, see [iOS setup](doc/ios.md)).

</details>

## Installing

command:

```bash
flutter pub add flutter_sharing_intent
```

pubspec.yaml:

```yaml
dependencies:
  flutter_sharing_intent: ^3.2.0
```

Requires Flutter 3.38+ and Dart 3.10+; iOS 13+ (Xcode 27 needs an app deployment target of 15+).
On an older Flutter (3.13 to 3.37), `flutter pub add flutter_sharing_intent` picks version 2.0.4, which does not
have the newer features described here.

## Quick start

```sh
flutter pub add flutter_sharing_intent
dart run flutter_sharing_intent:setup      # Android manifest, iOS Info.plist and the iOS Share Extension
```

That is all for a normal app. The script patches `AndroidManifest.xml` and `ios/Runner/Info.plist`, and
**creates the iOS Share Extension target** for you: its files, the App Groups capability on Runner and the
extension, embedding it in Runner, and linking the plugin into it. Afterwards open
`ios/Runner.xcworkspace` once and check that a **Team** is selected for both targets (Signing & Capabilities).

* It is idempotent (running it twice changes nothing), keeps a `.bak` copy of every file it changes, and
  supports `--dry-run` to show what it would do.
* `--android` or `--ios` limit it to one platform; `--no-extension` skips the Share Extension target;
  `--extension-name <name>` names it (default `ShareExtension`).
* Creating the extension needs Ruby and the `xcodeproj` gem, which CocoaPods installs (every Flutter iOS
  setup has them). Without them the script prints the manual Xcode steps instead.
* If your project already has a Share Extension, the script leaves it untouched.
* An app that still uses CocoaPods also gets the extension added to its `Podfile`; run `cd ios && pod install`.

<details>
<summary><b>Undo the setup</b></summary>

```sh
dart run flutter_sharing_intent:setup --undo             # add --dry-run to only see what it would do
```

Run it **before** you remove the plugin from `pubspec.yaml`, then run `flutter clean` (Xcode otherwise keeps
the old extension in `build/`), and `cd ios && pod install` if the app uses CocoaPods.

* It removes only what the setup added: the intent filter, the URL scheme, the Share Extension target and its
  App Group. Changes you made to those files since then are kept, and `launchMode` goes back to what it was.
* If you edited the extension's files, the folder is renamed to `ShareExtension.bak` instead of deleted.
* A Share Extension you made yourself, and an App Group you already had or use in another target, are left alone.
* `--android`, `--ios` and `--no-extension` limit it, as for the setup.

</details>

Prefer to edit the files yourself? Follow the manual steps in the [Android](doc/android.md) and [iOS](doc/ios.md) guides.

## Usage

The simplest way: one stream that delivers everything shared into your app, **exactly once and in
order** — first the content that launched the app (if it was closed), then every later share
(app in the foreground or background):

```dart
final subscription = FlutterSharingIntent.instance.sharedFiles.listen(
  (List<SharedFile> files) {
    for (final file in files) {
      // file.type: TEXT, URL, IMAGE, VIDEO, FILE ...  file.value: text, link or local path
    }
  },
  onError: (error) => debugPrint('Sharing error: $error'),
);

// when you no longer need it:
// subscription.cancel();
```

Listen at start-up (for example in `initState` of your root widget). A share that arrives before the
first listener is kept and delivered to it. There is no need to call `getInitialSharing()` or
`reset()` with `sharedFiles`; it is a broadcast stream and it never emits empty lists.

Each shared item is a `SharedFile` with `value` (a local path, or the text/URL), `type`, `mimeType`,
and for videos `thumbnail` and `duration`. It can also carry:

| Field | What it is |
| --- | --- |
| `title` | The page title that came with a shared link (Chrome, Safari…), or the subject the sender gave. |
| `mediaId` | Android: the MediaStore id of a shared photo/video (`null` for anything not in the media library, and always `null` on iOS, where a Share Extension is not given the Photos asset). |
| `target` | Which share target received it, when your app has several (see [Multiple share targets](doc/share-targets.md#multiple-share-targets)). |
| `name` | Web only: the file's original name (`value` is a `blob:` URL there). |

```dart
for (final file in files) {
  if (file.type == SharedMediaType.URL) print('${file.title}: ${file.value}');
  if (file.type == SharedMediaType.CONTACT) {
    for (final c in await file.readContacts()) {
      print('${c.displayName} ${c.phones} ${c.emails}');
    }
  }
}
```

`CONTACT` items are `.vcf` files (what the Contacts app shares). `readContacts()` parses vCard 2.1, 3.0
and 4.0 and returns the display name, name parts, organization, job title, phones, emails and
addresses (each with its `home` / `work` / `cell` label).

If files were shared but **none could be read** (the sender revoked access, an unreadable provider),
`sharedFiles` reports a `PlatformException` with code `UNREADABLE_SHARE` through `onError` instead of
staying silent; items that *can* be read are still delivered when only some fail.

<details>
<summary><b>Telling kinds of content apart (PDF, calendar, mailto…)</b></summary>


PDFs, calendar invites and mail links keep their existing types (`FILE`, `URL`) so nothing in an
existing app changes. Check them with `mimeType`, or with these helpers (which also fall back to the
file extension):

| Helper | True for |
| --- | --- |
| `file.isFile` | An image, video, file or contact: `value` is a path on the device (not text, a link or a web search). |
| `file.isPdf` | `application/pdf` / `.pdf`. |
| `file.isCalendar` | `text/calendar`, `text/x-vcalendar`, `application/ics` / `.ics`, `.vcs`. |
| `file.isMailto` | A `mailto:` link (a `URL`). |
| `file.isContact` | A contact card (`CONTACT`). |

`file.type` is always set. `file.mimeType` is whatever the platform reported and is `null` for plain
text and links; `file.resolvedMimeType` is never null (it falls back to `text/plain` for text,
`text/uri-list` for a link, or the type guessed from the file extension).

Unreadable shares are reported as the `UNREADABLE_SHARE` error described above.

</details>

<details>
<summary><b>Separate calls (advanced)</b></summary>


If you prefer to handle the launch content and later shares in different places, the lower-level
calls are still available (see the [Full Example](doc/full-example.md)):

- `getMediaStream()` — emits content shared **while the app is running** (foreground or background).
- `getInitialSharing()` — returns the content that **launched** the app (it was closed). Returned once.
- `reset()` — clears pending data you do not want delivered again.

Call both on start-up. Do not mix them with `sharedFiles` for the same data: `sharedFiles` already
consumes the launch content.

</details>

## More

Platform setup, optional features and fixes live in [doc/](doc/): [Android](doc/android.md),
[iOS](doc/ios.md), [share targets and silent share](doc/share-targets.md),
[web and desktop](doc/web-and-desktop.md), [full example](doc/full-example.md) and
[troubleshooting](doc/troubleshooting.md).
