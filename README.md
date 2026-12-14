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

## Try it without building (Android)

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

On iOS, build the example from source (it needs your own App Group, see [iOS setup](#ios-setup)).

## Installing

command:

```bash
flutter pub add flutter_sharing_intent
```

pubspec.yaml:

```yaml
dependencies:
  flutter_sharing_intent: ^3.1.1
```

Requires Flutter 3.41+ and Dart 3.11+; iOS 13+ (Xcode 27 needs an app deployment target of 15+).

## Quick start

```sh
flutter pub add flutter_sharing_intent
dart run flutter_sharing_intent:setup      # patches AndroidManifest.xml and ios/Runner/Info.plist
```

The script is idempotent, keeps a `.bak` copy of every file it changes, and supports `--dry-run`,
`--android` and `--ios`. Android is then done. iOS still needs a Share Extension target, which only
Xcode can create — follow [iOS setup](#ios-setup) (about 5 steps). Prefer to edit the files yourself?
Use the manual steps below.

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
| `target` | Which share target received it, when your app has several (see [Multiple share targets](#multiple-share-targets)). |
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

### Telling kinds of content apart (PDF, calendar, mailto…)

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

### Separate calls (advanced)

If you prefer to handle the launch content and later shares in different places, the lower-level
calls are still available (see the [Full Example](#full-example)):

- `getMediaStream()` — emits content shared **while the app is running** (foreground or background).
- `getInitialSharing()` — returns the content that **launched** the app (it was closed). Returned once.
- `reset()` — clears pending data you do not want delivered again.

Call both on start-up. Do not mix them with `sharedFiles` for the same data: `sharedFiles` already
consumes the launch content.

## Android setup

Add **one** intent filter to your launcher activity in `android/app/src/main/AndroidManifest.xml`
and set `launchMode` to `singleTask`:

```xml
<activity
    android:name=".MainActivity"
    android:launchMode="singleTask"
    ... >

    <!-- flutter_sharing_intent: text, URLs, images, videos and any file (single or multiple) -->
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <action android:name="android.intent.action.SEND_MULTIPLE" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="*/*" />
    </intent-filter>
</activity>
```

No storage permission is needed: shared files are copied through the temporary access the sending
app grants. Only add `READ_EXTERNAL_STORAGE` if a sender shares raw `file://` paths.

> **Note:** `android:launchMode="singleTask"` is required on your `MainActivity`. Without it, Android
> creates a new activity instance for each share intent instead of routing it to the running app,
> which means `getMediaStream()` never fires for background shares. If you need a different launch
> mode for another reason, `singleTop` also works.

> **Tip – Limiting which file types appear in the share sheet:** Each `<intent-filter>` block registers
> your app for that MIME type. The single `*/*` filter above accepts everything; to accept only some
> types, use the per-type filters below instead and keep just the ones you need. Your app then no longer
> appears in the system share sheet for the types you removed.

### Optional: accept only specific types (Android)

Use these **instead of** the single `*/*` filter above, inside the same `<activity>`:

```xml
<!--TODO: Add this filter, if you want to support sharing text into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="text/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing images into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="image/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multi images into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="image/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing videos into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="video/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multi videos into your app-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="video/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing any type of files-->
<intent-filter>
    <action android:name="android.intent.action.SEND" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="*/*" />
</intent-filter>

<!--TODO: Add this filter, if you want to support sharing multiple files of any type-->
<intent-filter>
    <action android:name="android.intent.action.SEND_MULTIPLE" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="*/*" />
</intent-filter>
```

### Optional: open links in your app (Android)

To also receive web links that open your app (for example `https://example.com/invite/...`), add this
second filter next to the one above, inside the same `<activity>`. It is **not** added by the setup
script, because the scheme and host are specific to your app:

```xml
<!--TODO:  Add this filter, if you want support opening urls into your app-->
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data
        android:scheme="https"
        android:host="example.com"
        android:pathPrefix="/invite" />
</intent-filter>
```

Change `scheme`, `host` and `pathPrefix` to your own link (a custom scheme such as `myapp://` also
works). The opened link arrives in `getInitialSharing()` / `getMediaStream()` as a `SharedFile` with
`type == SharedMediaType.URL` and the full link in `value`.

> This works on **Android only**. On iOS this plugin does not receive universal links; it only handles
> the URL its own Share Extension opens. Use your usual deep-link setup there.

**Shared link or opened link?** Both arrive as `SharedMediaType.URL`. `SharedFile.isViewAction` is `true`
when the link was *opened* with the app (an app link, a Firebase dynamic link, a `tel:` link) and `false` when
someone *shared* it, so you can route app links to your deep-link handling and ignore them as shares:

```dart
final shares = files.where((f) => !f.isViewAction);
```

For **`tel:` links** (the dialer action), add a filter with the `DIAL` action (or a `VIEW` filter with
`android:scheme="tel"`) inside the same `<activity>`; the number arrives as a `URL` item such as `tel:+15551234`:

```xml
<intent-filter>
    <action android:name="android.intent.action.DIAL" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="tel" />
</intent-filter>
```

### Optional: "Open with" for files (Android)

To appear in a file's **Open with** list, add a `VIEW` filter for the types you accept (here PDF) to your
main activity. The file is copied into the app cache and arrives like a share: its `type` is `FILE` (or
`IMAGE` / `VIDEO`), `value` is the copied path and `mimeType` is set. A web link opened the same way
still arrives as a `URL`.

```xml
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:mimeType="application/pdf" />
</intent-filter>
```

### Optional: `mailto:` / `sms:` links (Android)

To appear when the user taps a mail or SMS link, add a `SENDTO` filter to your main activity. The
address arrives as a `URL` item (`mailto:ada@example.com`); the subject (as `title`) and the body (as a
`TEXT` item) that came with it are kept.

```xml
<intent-filter>
    <action android:name="android.intent.action.SENDTO" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="mailto" />
</intent-filter>
```

## Multiple share targets

An app can show several entries in the share sheet, each opening the app and telling it which one the
user picked. Declare an `<activity-alias>` per extra target, with its own label and a `TARGET` entry;
the value arrives as `SharedFile.target` (`null` for the main activity).

```xml
<activity-alias
    android:name=".NotesShareAlias"
    android:targetActivity=".MainActivity"
    android:label="Send to Notes"
    android:exported="true">
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="text/*" />
    </intent-filter>
    <meta-data android:name="com.techind.flutter_sharing_intent.TARGET" android:value="notes" />
</activity-alias>
```

On iOS each Share Extension is a separate target: give each its own `FSIShareTarget` string in its
`Info.plist` (or override `shareTarget` in its `ShareViewController`).

## Share without opening the app

A share target can save the content and close, leaving the user where they were. The app receives it
through `sharedFiles` the next time it is on screen (at once if it is running in the background).

**Android:** declare the plugin's `SilentShareActivity` with the filters you want and a label the user
will recognise. The optional `SAVED_MESSAGE` shows a short toast.

```xml
<activity
    android:name="com.techind.flutter_sharing_intent.SilentShareActivity"
    android:label="Save for later"
    android:exported="true"
    android:theme="@android:style/Theme.Translucent.NoTitleBar"
    android:excludeFromRecents="true"
    android:taskAffinity=""
    android:noHistory="true">
    <intent-filter>
        <action android:name="android.intent.action.SEND" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="*/*" />
    </intent-filter>
    <meta-data android:name="com.techind.flutter_sharing_intent.TARGET" android:value="later" />
    <meta-data android:name="com.techind.flutter_sharing_intent.SAVED_MESSAGE" android:value="Saved for later" />
</activity>
```

Saved files are kept in the app's private storage (not the cache, which the system may clear) and are
removed after 7 days if never delivered.

**iOS:** set `FSIOpenHostApp` to `NO` in the Share Extension's `Info.plist` (or override `opensHostApp`
to return `false`). The extension saves the content and closes; several shares made before the app is
opened are all kept.

```xml
<key>FSIOpenHostApp</key>
<false/>
```

## iOS setup

iOS shares through a *Share Extension*: a small separate target that copies the content into an App
Group, then opens your app. The plugin ships the extension's code, so there is nothing to copy.

New Flutter apps use **Swift Package Manager (SPM)**, not CocoaPods, so the steps below need no
Podfile. If your app still uses CocoaPods, see [Using CocoaPods instead](#using-cocoapods-instead).
Requires Flutter 3.41 or newer and iOS 13+ (Xcode 27 needs an iOS 15+ deployment target).

#### 1. Create the Share Extension

In Xcode: **File → New → Target → Share Extension**, name it e.g. `Share Extension`, and choose
**Language: Swift** (the plugin's `FSIShareViewController` is Swift; an Objective-C extension cannot subclass it).
Give Runner and the extension the same deployment target.

#### 2. Register the URL scheme in [ios/Runner/Info.plist](./example/ios/Runner/Info.plist)

Done by `dart run flutter_sharing_intent:setup`. By hand:

```xml
<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleTypeRole</key>
        <string>Editor</string>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>SharingMedia-$(PRODUCT_BUNDLE_IDENTIFIER)</string>
        </array>
    </dict>
</array>
```

No photo-library permission is required: the extension copies files itself.

#### 3. Link the plugin into the Share Extension

Flutter adds the plugin to your `Runner` target for you, but the extension is a separate target, so it
needs the same package ([Flutter's documented step](https://docs.flutter.dev/platform-integration/ios/app-extensions)
for extra targets). The extension then compiles the plugin's code itself; it does not carry a second
Flutter engine, it uses the one embedded in your app.

1. Run `flutter pub get` once, so Flutter generates
   `ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`.
2. Open `ios/Runner.xcworkspace` in Xcode and select the **Share Extension** target.
3. Go to **General → Frameworks, Libraries, and Embedded Content** and click **+**.
4. Choose **FlutterGeneratedPluginSwiftPackage** from the list. If it is not listed: **Add Other… →
   Add Package Dependency… → Add Local…**, pick
   `ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`, and add it to the
   **Share Extension** target.

You only do this once. Skipping it fails the build with `Unable to resolve module dependency:
'flutter_sharing_intent'` in `ShareViewController.swift`.

#### 4. Add the App Group to both targets

In **Signing & Capabilities**, add the **App Groups** capability to **both** `Runner` and
`Share Extension`, with the *same* group: **`group.<your app bundle id>`**
(e.g. `group.com.example.myapp`). That is all: the plugin uses this name by default.

<details>
<summary>Need a different group id (flavors, existing group)?</summary>

Add `AppGroupId` to the Info.plist of **both** targets, with identical values:

```xml
<key>AppGroupId</key>
<string>$(CUSTOM_GROUP_ID)</string>
```

and define the user-defined build setting `CUSTOM_GROUP_ID` in **both** targets. An empty or
undefined value falls back to `group.<your app bundle id>`. A mismatch between the two targets is the
most common reason the share callback never fires — see Troubleshooting.
</details>

#### 5. Configure [ios/Share Extension/Info.plist](./example/ios/Share%20Extension/Info.plist)

Replace the generated `NSExtension` dictionary with the types you accept:

```xml
<key>NSExtension</key>
<dict>
    <key>NSExtensionAttributes</key>
    <dict>
        <key>PHSupportedMediaTypes</key>
        <array>
            <!-- To share video into your app-->
            <string>Video</string>
            <!-- To share images into your app-->
            <string>Image</string>
        </array>

        <key>NSExtensionActivationRule</key>
        <dict>
            <!-- Needed so every key below is honoured; without it the app can be missing from the
                 share sheet of some apps (Notes, for example). -->
            <key>NSExtensionActivationDictionaryVersion</key>
            <integer>2</integer>
            <!-- To share text into your app -->
            <key>NSExtensionActivationSupportsText</key>
            <true/>
            <!-- TO share urls into your app -->
            <key>NSExtensionActivationSupportsWebURLWithMaxCount</key>
            <integer>1</integer>
            <!-- To share images into your app -->
            <key>NSExtensionActivationSupportsImageWithMaxCount</key>
            <integer>20</integer>
            <!-- To share video into your app -->
            <key>NSExtensionActivationSupportsMovieWithMaxCount</key>
            <integer>10</integer>
            <!-- To share other files into your app -->
            <key>NSExtensionActivationSupportsFileWithMaxCount</key>
            <integer>10</integer>
            <!-- To share plain text into your app -->
            <key>NSExtensionActivationSupportsPlainText</key>
            <true/>
        </dict>
    </dict>
    <key>NSExtensionMainStoryboard</key>
    <string>MainInterface</string>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.share-services</string>
</dict>
```

Delete the entries for types you do not want; the app then no longer appears in the share sheet for them.

**Version keys (App Store).** The extension's Info.plist must also carry the same version as the app, or
App Store Connect rejects the upload (`CFBundleShortVersionString` / `CFBundleVersion` missing). Make sure it has:

```xml
<key>CFBundleShortVersionString</key>
<string>$(FLUTTER_BUILD_NAME)</string>
<key>CFBundleVersion</key>
<string>$(FLUTTER_BUILD_NUMBER)</string>
```

and that the extension target's build configurations use the same Flutter `.xcconfig` files as Runner
(Project → Info → Configurations), so those variables have a value. Alternatively set
`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` of the extension to Runner's.

**Accept only PDFs, or only audio.** The dictionary above matches broad groups of types. To make the app
appear only for one kind of file (or for PDFs from Safari or Outlook, which are offered as in-memory data
instead of files), replace the whole `NSExtensionActivationRule` dictionary with a predicate string:

```xml
<key>NSExtensionActivationRule</key>
<string>SUBQUERY (extensionItems, $extensionItem, SUBQUERY ($extensionItem.attachments, $attachment,
  ANY $attachment.registeredTypeIdentifiers UTI-CONFORMS-TO "com.adobe.pdf").@count &gt;= 1).@count &gt;= 1</string>
```

Use `public.audio` (or any other type identifier) instead of `com.adobe.pdf`. A predicate string and the
dictionary form cannot be combined; join several types with `OR` inside the predicate.

**No "Post" sheet.** The share sheet no longer flashes the compose card (text field and Post button) while
the share is processed; it stays invisible, and the "Preparing…" overlay appears only for long copies. If
you want the compose card (to let the user type a message), override `shouldAutoRedirect()` to return
`false`, or override `hidesComposeSheet` in your `ShareViewController`. The text typed there arrives as
`SharedFile.message`.

#### 6. Make `ShareViewController` inherit `FSIShareViewController`

Replace the generated [ios/Share Extension/ShareViewController.swift](./example/ios/Share%20Extension/ShareViewController.swift):

```swift
// If you get a `no such module 'flutter_sharing_intent'` error, go to Build Phases of your
// Runner target and move `Embed Foundation Extension` above `Thin Binary`.

import flutter_sharing_intent

class ShareViewController: FSIShareViewController {

    // Return false to keep the share sheet open and redirect only when the user taps "Post".
    // override func shouldAutoRedirect() -> Bool { false }
}
```

#### 7. Forward the URL in your [ios/Runner/AppDelegate.swift](./example/ios/Runner/AppDelegate.swift)

> **⚠️ IMPORTANT NOTE**
> Do **NOT** replace your existing `AppDelegate.swift` file or remove any existing code.
> You should **add the following snippet** to your current file and merge it with your existing logic.
> Keep any other URL handling logic you already have (Firebase, uni_links, deep links, etc.).

```swift
import flutter_sharing_intent
// ...
override func application(_ app: UIApplication, open url: URL,
                          options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    let sharingIntent = SwiftFlutterSharingIntentPlugin.instance
    /// if the url is made from SwiftFlutterSharingIntentPlugin then handle it with plugin [SwiftFlutterSharingIntentPlugin]
    if sharingIntent.hasSameSchemePrefix(url: url) {
        return sharingIntent.application(app, open: url, options: options)
    }
    // Proceed url handling for other Flutter libraries like uni_links
    return super.application(app, open: url, options: options)
}
```

#### 8. UIScene lifecycle (required on newer iOS)

> **Without this step the app crashes immediately on launch on newer iOS versions** (iOS 27 and later;
> the crash report shows `UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`, and older
> versions log "`UIScene` lifecycle will soon be required"). Apps created with Flutter 3.38+ already
> have it; older apps must migrate. It also matters for sharing: a share that launches a closed app
> creates the app's first scene.

Follow [docs.flutter.dev/to/uiscene-migration](https://docs.flutter.dev/to/uiscene-migration). In short:

1. Add `ios/Runner/SceneDelegate.swift`:
   ```swift
   import Flutter
   import UIKit

   class SceneDelegate: FlutterSceneDelegate {
   }
   ```
   and add the file to the **Runner** target in Xcode.
2. Add the scene manifest to `ios/Runner/Info.plist`:
   ```xml
   <key>UIApplicationSceneManifest</key>
   <dict>
   	<key>UIApplicationSupportsMultipleScenes</key>
   	<false/>
   	<key>UISceneConfigurations</key>
   	<dict>
   		<key>UIWindowSceneSessionRoleApplication</key>
   		<array>
   			<dict>
   				<key>UISceneClassName</key>
   				<string>UIWindowScene</string>
   				<key>UISceneConfigurationName</key>
   				<string>flutter</string>
   				<key>UISceneDelegateClassName</key>
   				<string>$(PRODUCT_MODULE_NAME).SceneDelegate</string>
   				<key>UISceneStoryboardFile</key>
   				<string>Main</string>
   			</dict>
   		</array>
   	</dict>
   </dict>
   ```
3. In `AppDelegate.swift`, adopt `FlutterImplicitEngineDelegate` and move
   `GeneratedPluginRegistrant.register(...)` out of `didFinishLaunchingWithOptions`:
   ```swift
   @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
     func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
       GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
     }
   }
   ```

The plugin registers itself as a `FlutterSceneLifeCycleDelegate`, so shares keep working under UIScene.
If your router still receives `SharingMedia-<bundle>://...` URLs, ignore that scheme there: the content
is already delivered through `sharedFiles` / `getInitialSharing`.

> **Files:** on iOS, shared files are copied into your App Group container and on Android into the app
> cache. Both are cleaned of copies older than 7 days; delete files earlier yourself when you are done.

### Optional: contacts, titles and "Open in" (iOS)

* **Contacts:** the Contacts app shares a contact as a vCard; it arrives as `SharedMediaType.CONTACT`
  (a `.vcf` file in the App Group). `NSExtensionActivationSupportsFileWithMaxCount` in the extension's
  `Info.plist` is what lets it appear for contacts.
* **Page title:** Safari sends the page title next to the link; it arrives as `SharedFile.title`.
* **"Open in" for files:** to receive files that the Files app or another app opens *with your app*
  (not through the Share Extension), declare the types in `ios/Runner/Info.plist`. They arrive like a
  share, copied into the app's cache. Apps that do not declare document types are not affected.

```xml
<key>CFBundleDocumentTypes</key>
<array>
    <dict>
        <key>CFBundleTypeName</key>
        <string>Any file</string>
        <key>CFBundleTypeRole</key>
        <string>Viewer</string>
        <key>LSHandlerRank</key>
        <string>Alternate</string>
        <key>LSItemContentTypes</key>
        <array><string>public.item</string></array>
    </dict>
</array>
```

### Using CocoaPods instead

Only for apps that still build with CocoaPods (Flutter's `enable-swift-package-manager: false` opt-out,
which the Flutter team discourages and plans to remove). Instead of step 3, add the extension to your
[ios/Podfile](./example/ios/Podfile):

```ruby
target 'Runner' do
  use_frameworks!
  use_modular_headers!

  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))

  # Use the exact name of the extension target you created.
  target 'Share Extension' do
    inherit! :search_paths
  end
end
```

then run `pod install`. If the build says `'Flutter/Flutter.h' file not found`, `use_frameworks!` is
missing. On Xcode 27, Flutter's own pod still declares an iOS 13 target; add this to your Podfile's
`post_install` so every pod is at least iOS 15:

```ruby
installer.pods_project.targets.each do |target|
  target.build_configurations.each do |config|
    if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 15.0
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end
end
```

## Web

An installed web app (PWA) can appear in the browser's share sheet through the
[Web Share Target API](https://developer.mozilla.org/docs/Web/Manifest/share_target). The shared
content arrives through the same `sharedFiles` stream.

**Text, links and a title only** — add this to `web/manifest.json` (no service worker needed). The
page is opened with `title`, `text` and `url` query parameters, which the plugin reads once and then
removes from the address bar:

```json
"share_target": {
  "action": "./",
  "method": "GET",
  "params": { "title": "title", "text": "text", "url": "url" }
}
```

**Files as well** — a share with files is a `POST`, which only a service worker can read. Copy
[`example/web/share-target-sw.js`](./example/web/share-target-sw.js) to your `web/` folder, register
it in `web/index.html` (`navigator.serviceWorker.register('share-target-sw.js')`, or
`importScripts` it from your own worker), and use this manifest entry instead:

```json
"share_target": {
  "action": "share-target",
  "method": "POST",
  "enctype": "multipart/form-data",
  "params": {
    "title": "title", "text": "text", "url": "url",
    "files": [{ "name": "files", "accept": ["*/*"] }]
  }
}
```

Files arrive with `value` = a `blob:` URL, `name`, `mimeType` and `type`. Browsers only offer a web
app as a share target once it is **installed**, and only over HTTPS (or `localhost`). Safari and Firefox
do not support the API.

## macOS

Files opened with the app ("Open With", dropped on the Dock icon, `open -a MyApp file.pdf`) arrive
through `sharedFiles` with their path. Declare the types in `macos/Runner/Info.plist`
(`CFBundleDocumentTypes`, as in the iOS snippet above, see
[`example/macos/Runner/Info.plist`](./example/macos/Runner/Info.plist)). Files are used in place (not
copied). Only file URLs are taken; your own deep links are left alone. There is no macOS Share
Extension.

## Windows and Linux

The system passes "Open with" files (and links on the command line) to the app as arguments. Hand them
to the plugin from `main`:

```dart
void main(List<String> args) {
  FlutterSharingIntent.instance.handleLaunchArguments(args);
  runApp(const MyApp());
}
```

Existing files become `IMAGE` / `VIDEO` / `CONTACT` / `FILE` items (type and `mimeType` from the
extension), `http(s)://` and `mailto:` arguments become `URL` items, flags and anything else are
ignored. Registering your app as the handler for a file type is done in your installer / `.desktop`
file. This is plain Dart (no native code); it has not been run on Windows or Linux hardware yet.

## Full Example

This example uses the separate calls (`getMediaStream()` + `getInitialSharing()`). For the shorter
one-stream version see [Usage](#usage).

```dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late StreamSubscription _intentDataStreamSubscription;
  List<SharedFile>? list;

  @override
  void initState() {
    super.initState();
    // For sharing coming from outside the app while the app is in memory
    _intentDataStreamSubscription = FlutterSharingIntent.instance
        .getMediaStream()
        .listen((List<SharedFile> value) {
      setState(() => list = value);
      _handleSharedFiles(value);
    }, onError: (err) {
      print("getIntentDataStream error: $err");
    });

    // For sharing coming from outside the app while the app is closed
    FlutterSharingIntent.instance
        .getInitialSharing()
        .then((List<SharedFile> value) {
      setState(() => list = value);
      _handleSharedFiles(value);
    });
  }

  // Always check file.type on each individual SharedFile in a loop.
  // Do NOT compare list.map((f) => f.type) to an enum — that always returns false.
  void _handleSharedFiles(List<SharedFile> sharedFiles) {
    for (final file in sharedFiles) {
      switch (file.type) {
        case SharedMediaType.URL:
          print("Shared URL: ${file.value}");
        case SharedMediaType.TEXT:
          print("Shared text: ${file.value}");
        case SharedMediaType.IMAGE:
          print("Shared image path: ${file.value}");
        case SharedMediaType.VIDEO:
          print("Shared video: ${file.value}, thumbnail: ${file.thumbnail}");
        case SharedMediaType.FILE:
          print("Shared file: ${file.value}, mimeType: ${file.mimeType}");
        default:
          print("Shared other: ${file.value}");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Plugin example app')),
        body: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            child: Text('Sharing data: \n${list?.join("\n\n")}\n'),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _intentDataStreamSubscription.cancel();
    super.dispose();
  }
}
```

> **Tip:** Always check `file.type` on each individual `SharedFile` in a loop.
> Comparing `sharedFiles.map((f) => f.type) == SharedMediaType.URL` compares an
> `Iterable` to an enum value and always returns `false`.

## Troubleshooting

* Error: `Unable to resolve module dependency: 'flutter_sharing_intent'` / No such module 'flutter_sharing_intent'
  * Swift Package Manager (default): the **Share Extension** target is not linked to the plugin. Do [step 3](#3-link-the-plugin-into-the-share-extension).
  * CocoaPods: Go to Build Phases of your Runner target and move `Embed Foundation Extension` to the top of `Thin Binary`, and make sure the extension target is in your Podfile.


* Error: App does not build after adding Share Extension?
  * Fix: Check Build Settings of your share extension and remove everything that tries to import Cocoapods from your main project. i.e. remove everything under `Linking/Other Linker Flags` 

* You might need to disable bitcode for the extension target

* Error: Invalid Bundle. The bundle at 'Runner.app/Plugins/Sharing Extension.appex' contains disallowed file 'Frameworks'
    * Fix: https://stackoverflow.com/a/25789145/2061365

* Error (Xcode): Cycle inside Runner; building could produce unreliable results.
  * This build cycle is triggered when the `Embed App Extensions` phase runs after `Thin Binary` in the Runner target's Build Phases. Xcode ends up with a circular dependency between copying the `.appex` bundle and stripping/processing binaries.
  * Fix: In Xcode, open your **Runner** target → **Build Phases** tab. Drag the **Embed Foundation Extensions** (or **Embed App Extensions**) phase so it appears **above** the **Thin Binary** phase. Clean the build folder (`Product → Clean Build Folder`) and rebuild.
  * Reference: [Flutter issue #135739](https://github.com/flutter/flutter/issues/135739)

* App Store Connect rejects the extension: `CFBundleShortVersionString` / `CFBundleVersion` missing
  * Add the two version keys to the Share Extension's Info.plist (see step 5 above).

* The app never appears in the iOS share sheet
  * In Runner → **Build Phases → Embed Foundation Extensions**, make sure **"Copy only when installing" is unchecked** (checked, the extension is left out of Debug and Profile builds).
  * Check the extension's `NSExtensionActivationRule` (and `NSExtensionActivationDictionaryVersion`), and that the extension and Runner share the App Group.

* Error (Xcode): API unavailable in app extensions / "Require Only App-Extension-Safe API"
  * The plugin compiles for app extensions (it avoids `UIApplication.shared`), so you can keep **Require Only App-Extension-Safe API = YES** on the Share Extension target.

* Error (Xcode, CocoaPods only): `'Flutter/Flutter.h' file not found`
  * This usually means `use_frameworks!` is missing from your `ios/Podfile`. The plugin requires dynamic frameworks.
  * Fix: Add `use_frameworks!` inside the `target 'Runner' do` block in your `ios/Podfile` (see the Podfile snippet in the iOS Setup section above), then run `pod install` again.

* Error (Xcode 27): `The iOS deployment target 'IPHONEOS_DEPLOYMENT_TARGET' is set to 13.0/14.0, but the range of supported deployment target versions is 15.0 to ...`
  * Fix: set the iOS deployment target of **Runner** and **Share Extension** to 15.0 or higher (Build Settings → Deployment). With CocoaPods also raise the Podfile platform and add the `post_install` snippet from [Using CocoaPods instead](#using-cocoapods-instead).

* iOS: a large video takes a while before the app opens
  * The Share Extension has to copy the file into the App Group first. It shows a "Preparing…" overlay with a progress bar during that time. Override `showsProgress` (return `false` to hide it) or `progressMessage(completed:total:)` (to localize the text) in your `ShareViewController`.
  * Android copies shared content in the app after it opens, with no progress signal yet; large files can take a few seconds before `sharedFiles` emits.

* iOS: the share sheet closes but my app does not open (the shared file shows up when I open the app myself)
  * Apple provides **no supported way** for a Share Extension to open its containing app, and on recent iOS versions (18 and later) the system often refuses. The shared content is still saved: it reaches your app through `sharedFiles` / `getInitialSharing()` as soon as the app comes to the foreground.
  * The plugin tries to open the app in this order: `UIApplication` reached through the responder chain, then `NSExtensionContext.open`. If neither works it shows "Saved. Open the app to continue." instead of closing silently.
  * Customize it in your `ShareViewController`: override `hostAppNotOpenedMessage` (e.g. to localize), `hostAppDidNotOpen()` (your own UI), or return `false` from `usesResponderChainOpen` to skip the responder-chain attempt.
  * To see what happened on a device, call `FlutterSharingIntent.instance.shareDebugLogs()` and look for the `redirectToHostApp:` lines (`handled=`, `success=`).

* iOS console: `Couldn't read values in CFPrefsPlistSource ... kCFPreferencesAnyUser ... detaching from cfprefsd`
  * A harmless system message printed when an App Group's `UserDefaults` is read. The shared data is still read correctly; you can ignore it.

* iOS: the app crashes immediately when it opens (after a share, or on launch)
  * Check the crash report for `UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`: your app has not adopted the UIScene lifecycle, which newer iOS versions enforce. Do [step 8](#8-uiscene-lifecycle-required-on-newer-ios).

* iOS: App loads after sharing, but the sharing callback never fires / `getMediaStream()` receives no data
  * The most common cause is an **App Group ID mismatch** between the Runner target and the Share Extension target.  The Share Extension writes to one group container and the plugin reads from a different one, so the data is never delivered.
  * Fix (default setup): both `Runner` and `Share Extension` must have the **App Groups** capability with the *same* group, `group.<your app bundle id>` (Signing & Capabilities). The extension's bundle id must be `<app bundle id>.<extension name>`.
  * Custom group id: if you set `AppGroupId` in the Info.plist files, the value must be **identical** in `Runner` and `Share Extension` (and the `CUSTOM_GROUP_ID` build setting defined in both). An empty value falls back to `group.<your app bundle id>`.
  * Still stuck? Call `FlutterSharingIntent.instance.shareDebugLogs()` and read the `[ShareVC]` / `[Plugin]` lines: they print the group id each side resolved.


* Android: sharing from Chrome opens my app inside Chrome's task / the share is not received
  * `android:launchMode="singleTask"` on the main activity is required. If a share from Chrome still
    starts the app in Chrome's own task, restart it in its own task from `MainActivity`:
    ```kotlin
    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == taskId) {
            finish()
            startActivity(Intent(intent).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        super.onCreate(savedInstanceState)
    }
    ```

* Android: I share a file from my own app's `FileProvider` to my own app and nothing arrives
  * The plugin refuses `content://` URIs that belong to **your own app's providers**: another app could
    otherwise point a share at them and read your private files through you. If you really share your own
    files to yourself, opt back in with
    `<meta-data android:name="com.techind.flutter_sharing_intent.ALLOW_OWN_PROVIDERS" android:value="true"/>`
    inside `<application>`.

* Error (Xcode 16+, CocoaPods): `PBXFileSystemSynchronizedRootGroup` when running `pod install`, or `No such module 'flutter_sharing_intent'` although `Embed Foundation Extensions` is first
  * Fix: right-click the Share Extension folder in Xcode and choose **Convert to Group**, then run `pod install` again. (Not needed with Swift Package Manager.)

* My PDF / calendar (`.ics`) / other file has no special type
  * They arrive as `FILE` with the right `mimeType` (`application/pdf`, `text/calendar`). Only contacts get their own `CONTACT` type.

* How do I get the file extension from a shared file?
  * The `SharedFile.mimeType` field contains the MIME type string (e.g. `"image/jpeg"`, `"application/pdf"`).  Derive the extension from it:
  ```dart
  import 'package:mime/mime.dart'; // add mime: ^1.0.0 to pubspec.yaml
  final ext = extensionFromMime(file.mimeType ?? ''); // e.g. "jpeg", "pdf"
  ```
  * Alternatively, use `path` package: `extension(file.value)` returns the extension from the cached file path (e.g. `".jpg"`).  This works for most shared files but may return an empty string for content URIs that were resolved without an extension.