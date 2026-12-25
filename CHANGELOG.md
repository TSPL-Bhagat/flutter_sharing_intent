# Changelog
All notable changes to this project will be documented in this file.

## 3.2.0
**New**
* `dart run flutter_sharing_intent:setup` now also creates the iOS Share Extension target: its Swift,
  Info.plist and entitlements files, the App Groups capability on Runner and the extension, embedding it in
  Runner (ahead of "Thin Binary"), and linking the plugin into it (Swift Package Manager, or the Podfile for
  CocoaPods apps). The only manual step left is choosing a Team in Xcode. It is idempotent, keeps `.bak`
  backups, supports `--dry-run`, and `--no-extension` / `--extension-name <name>`. It uses the Ruby
  `xcodeproj` gem that CocoaPods installs; without it the script prints the manual steps as before.
* `dart run flutter_sharing_intent:setup --undo` removes what the setup added (intent filter, `launchMode`,
  URL scheme, Share Extension target, App Group, Podfile entry) and keeps your other changes. Edited extension
  files are renamed to `<name>.bak`, not deleted, and an extension you made yourself is left alone.
* Works with Flutter 3.38+ and Dart 3.10+ again (3.0.0 had raised this to Flutter 3.41 / Dart 3.11). On iOS and
  macOS, Flutter 3.38 to 3.40 needs CocoaPods, which is their default; Swift Package Manager needs 3.41+.

**Fixes**
* Android: the build failed with `Could not find method kotlin()` on Flutter versions before 3.44.
* `setup` exits with code 1 when a step fails; it always exited with 0, so scripts and CI could not tell.

## 3.1.1
Fixes and additions from a full review of reported sharing issues and pull requests.

**New**
* `SharedFile.isViewAction` is `true` when a link or file was *opened* with the app (an Android app link,
  Firebase dynamic link or `tel:` link, "Open with", iOS "Open in", a file opened on macOS or from the
  desktop command line) and `false` for a share, so app links can be told apart from shared URLs.
* Android: `tel:` links (the `DIAL` action) arrive as a `URL` item.
* iOS: `appGroupId`, `hostAppBundleIdentifier` and `sharedContainerURL` of `FSIShareViewController` are public.

**Fixes**
* iOS: the plugin compiles for app extensions (no `UIApplication.shared` / `addApplicationDelegate`), so the
  Share Extension target can keep "Require Only App-Extension-Safe API = YES".
* iOS: the Share Extension no longer flashes the compose card ("Post" sheet) while a share is processed.
  `hidesComposeSheet` / `shouldAutoRedirect()` can turn that off.
* iOS: text typed in the compose card is delivered as `SharedFile.message` also when files are attached.
* iOS: a document offered next to plain text (Acrobat's "Send a copy" gives a PDF plus text) is delivered as
  the file, not as the text.
* Android: after the system kills the app process, the share it had already delivered is no longer delivered
  a second time before the new one.
* README: Swift as the extension language, `NSExtensionActivationDictionaryVersion`, the extension's
  `CFBundleShortVersionString` / `CFBundleVersion`, unchecking "Copy only when installing", accepting only
  PDFs or audio, and `tel:` / app-link setup.

## 3.1.0
**New**
* **Contacts:** a shared contact card (vCard) arrives as `SharedMediaType.CONTACT` on Android, iOS and
  macOS. `SharedFile.readContacts()` parses vCard 2.1 / 3.0 / 4.0 into `SharedContact` (name, phones,
  emails, organization, addresses, with their labels).
* **Kind helpers:** `SharedFile.isFile`, `isPdf`, `isCalendar`, `isMailto` and `isContact` tell PDFs,
  calendar invites, mail links and contacts apart (by `mimeType`, then file extension) without adding
  new types, so existing `FILE` / `URL` checks keep working. `SharedFile.resolvedMimeType` is never
  null (the reported `mimeType`, else a guess from the type and file name); `mimeType` is unchanged.
  The example app shows the type and mime type on every shared item.
* **Page title:** `SharedFile.title` carries the page title / subject that came with a share (Android
  `EXTRA_SUBJECT`, iOS Safari's item title).
* **Media id:** `SharedFile.mediaId` is the MediaStore id of a shared photo or video on Android (also
  from the document and photo-picker URIs). iOS cannot provide one.
* **Multiple share targets:** `SharedFile.target` says which entry the user picked: an Android
  `<activity-alias>` with a `TARGET` meta-data value, or an iOS Share Extension with `FSIShareTarget`.
* **Share without opening the app:** Android `SilentShareActivity` and iOS `FSIOpenHostApp = NO` save
  the content and close; the app receives it through `sharedFiles` when it is next on screen (at once
  if it is in the background). Several silent shares in a row are all kept.
* **Web:** Web Share Target support (`title` / `text` / `url`, and files through the included
  `share-target-sw.js` service worker). **macOS:** files opened with the app arrive as shares.
  **Windows / Linux:** `handleLaunchArguments(args)` turns "Open with" files and links into shares.
* **Android:** `mailto:` / `sms:` / `smsto:` links (`ACTION_SENDTO`) arrive as a `URL` item with the
  subject and body.
* **iOS:** "Open in" for files from the Files app or another app (declare `CFBundleDocumentTypes`);
  attachments that arrive as raw data (an in-memory PDF or vCard) keep a real name, extension and mime
  type; text-like files (`.csv`, `.ics`) are copied instead of delivered as an unreadable file URL; an
  image that only exists in memory (an unsaved screenshot) falls back to the image object.
* When files were shared but none could be read, `sharedFiles` now reports a `PlatformException`
  (`UNREADABLE_SHARE`) instead of staying silent.

**Fixes**
* **Security (Android):** `content://` URIs that point at the host app's own providers (a
  `FileProvider`, a database provider) are refused, so another app cannot make the plugin read the host
  app's private files. Opt back in with `ALLOW_OWN_PROVIDERS` if you share your own files to yourself.
* **Podspec:** the Swift explicit-modules setting had a name Xcode does not recognise
  (`SWIFT_EXPLICIT_MODULES_ENABLED`); it is now `SWIFT_ENABLE_EXPLICIT_MODULES` (CocoaPods users on
  Xcode 26+).
* **Security (iOS):** the Share Extension no longer trusts the sender's file name. A shared URL ending
  in `..` made the copy target `FSIShares/<uuid>/..`, and the extension deletes an existing target before
  copying, so it removed the whole `FSIShares` folder (every other pending share). Names are now reduced
  to a plain file name (separators, control characters, `.` and `..` rejected, generated name as
  fallback), and the final destination is checked to be directly inside its own folder. **Update if you
  use 3.0.0.**
* **iOS (UIScene):** `scene(_:willConnectTo:options:)` returned `true` for every launch, including
  universal links and widget URLs that are not shares. Flutter skips deep linking when a plugin claims a
  connection, so a host app using deep links lost its cold-start route. It now returns `true` only for
  the plugin's own share URL.
* **Android:** "Open with" on a file (`ACTION_VIEW` with a `content://` or `file://` URI) now arrives
  as a file (path copied into the app cache, with its mime type), like a share. Links (`https`, custom
  schemes) are still delivered as `URL`. Add a `VIEW` intent filter with the file's mime type to your
  manifest (see the README).
* **Android:** `build.gradle` uses `=` assignment syntax (the space-separated form is deprecated in
  Gradle 9).

## 3.0.0
**Breaking:** requires Flutter 3.41+ and Dart 3.11+, iOS 13+, and iOS apps must use the UIScene
lifecycle and link the plugin into their Share Extension (see the README, iOS steps 3 and 8). Also
includes the 2.1.0 changes, which were never published to pub.dev.

* **iOS:** the Share Extension shows a "Preparing…" overlay with a progress bar while it copies large
  files (a long video can take several seconds). It appears only if preparing takes longer than 0.4 s,
  so quick shares do not flash it, and it never touches the copy itself. Turn it off or localize it by
  overriding `showsProgress` / `progressMessage(completed:total:)` in your `ShareViewController`.
* **Example:** shared content is now previewed (image, video thumbnail with length, file name / type /
  size, text and links).
* **iOS (important):** apps that have not adopted the UIScene lifecycle crash immediately on launch on
  newer iOS (`UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`). The example app now
  uses it (`SceneDelegate`, scene manifest, plugin registration in `didInitializeImplicitFlutterEngine`)
  and README step 8 explains the migration and is no longer optional.
* **iOS:** the Share Extension hand-off to the host app is more robust on iOS 18+. Apple offers no
  supported way for a Share Extension to open its app and `NSExtensionContext.open` is not honoured
  for them on recent versions, so the plugin now first tries `UIApplication` through the responder
  chain, then `NSExtensionContext.open`, logs every attempt, and, if the app still did not open, tells
  the user "Saved. Open the app to continue." instead of closing silently. New overridable members on
  `FSIShareViewController`: `usesResponderChainOpen`, `hostAppNotOpenedMessage`, `hostAppDidNotOpen()`.
* **Requires Flutter 3.41+ / Dart 3.11+ and iOS 13+** (`flutter: ">=3.41.0"`, `sdk: ^3.11.0`,
  iOS deployment target 13.0 in the podspec and `Package.swift`). Flutter's own minimum is already
  iOS 13; Xcode 27 additionally needs your app's deployment target to be 15.0 or higher.
* **iOS (Swift Package Manager):** `Package.swift` now depends on `FlutterFramework`, as Flutter's
  plugin migration guide requires, which also removes Flutter's "missing a dependency on
  FlutterFramework" warning.
* **iOS setup for new apps:** the README now leads with the Swift Package Manager steps (link
  `FlutterGeneratedPluginSwiftPackage` into the Share Extension target; no Podfile). The Podfile
  steps moved to "Using CocoaPods instead". Without that link the extension fails with
  `Unable to resolve module dependency: 'flutter_sharing_intent'`.
* **Security (Android, "Dirty Stream"):** shared file names supplied by the sending app are no longer
  used to build a path in the cache root. The name is reduced to a plain file name (path separators
  and all control characters removed, `.` / `..` rejected), and the copy always goes into its own
  random folder, so a hostile name cannot escape it or overwrite an existing file. The previously
  flagged `MyFileDirectory.getDataColumn` is removed.
* **New:** `FlutterSharingIntent.instance.sharedFiles` — a single broadcast stream that delivers the
  launch content first and then every later share, exactly once and in order, never emitting empty
  lists. It replaces the `getInitialSharing()` + `getMediaStream()` + `reset()` combination and
  removes the duplicate delivery you could get on iOS when calling both. The existing API is
  unchanged.
* **iOS:** `getInitialSharing()` no longer discards a newer share that arrived before the call when
  there was no launch content (Android already behaved this way).
* **iOS:** Fixed shared file paths staying percent-encoded (files with spaces or
  non-ASCII characters could not be opened from Dart).
* **iOS:** Fixed a data race when several attachments were loaded at once (lost /
  reordered items, possible crash); attachments from every `NSExtensionItem` are now
  processed, in order, exactly once. Load errors are shown on the main thread.
* **iOS:** Shared files are stored in `FSIShares/<uuid>/` inside the App Group so equal
  file names can't overwrite each other; copies older than 7 days are removed.
* **iOS:** No longer traps on a video with an unknown duration or on a JSON encoding
  error; added the `sceneDidBecomeActive` fallback for UIScene apps.
* **Android:** Text shared as a `CharSequence` (Gmail, Docs, Keep, ...) is no longer
  dropped.
* **Android:** Files are copied, and video thumbnails/durations read, on a background
  thread (no more ANR on large videos). A share that can't be read is skipped and logged
  instead of crashing the app at launch.
* **Android:** Files are copied through the `ContentResolver` into `cache/fsi/<uuid>/`
  (no storage permission needed, no name collisions, old copies cleaned after 7 days).
  `file://` URIs pointing into the app's private storage are refused.
* **Android:** `mimeType` is now populated, and used to classify files without extension.
* **Android:** A launch share is no longer delivered again after the activity is
  recreated (e.g. dark-mode / locale change).
* **Both:** A share already delivered to the stream is no longer replayed when the
  stream is re-subscribed.
* **Setup:** new `dart run flutter_sharing_intent:setup` patches `AndroidManifest.xml` (launcher
  `launchMode` + one intent filter) and `ios/Runner/Info.plist` (URL scheme). Idempotent, keeps
  `.bak` copies, supports `--dry-run`.
* **Setup (Android):** one `*/*` intent filter (`SEND` + `SEND_MULTIPLE`) replaces the eight filters
  from the README; no storage permission is needed.
* **Setup (iOS):** the App Group now defaults to `group.<app bundle id>`; `AppGroupId` /
  `CUSTOM_GROUP_ID` are optional, and an empty or unresolved value falls back to the default.
  The debug logger in the Share Extension now resolves the same group as the rest of the plugin.
* **iOS:** removed the unused Photos (`PHAsset`) code, so `NSPhotoLibraryUsageDescription` is no
  longer needed; removed ~100 lines of dead/commented code; the privacy manifest now declares the
  file-timestamp API used by the stale-share cleanup.
* **Android:** the plugin's `AndroidManifest.xml` is now an empty manifest (it only held comments).
* `SharedFile.fromJson` no longer throws on an unknown type index.
* Fixed the Android unit tests and the example widget test; added Dart tests.

## 2.1.0
* Add UIScene lifecycle support (Flutter 3.38+). Plugin now registers as a
  `FlutterSceneLifeCycleDelegate` and mirrors the existing `UIApplicationDelegate`
  hooks on `scene(_:willConnectTo:options:)`, `scene(_:openURLContexts:)`, and
  `scene(_:continue:)`. Fixes shared URLs not being received once the host
  app adopts UISceneDelegate. Closes #6, #74.
* Bumped minimum Flutter to 3.38.0 and Dart SDK to 3.10.0.
* See README iOS step 8 ("UIScene lifecycle") for the required host-app changes.

## 2.0.4
* Fixed iOS issue #72
* Update README.md

## 2.0.3
* Update README.md iOS setup instructions
* Fixed iOS issues -  #65, #55, #41, #4


## 2.0.2
* Update README.md iOS setup instructions

## 2.0.1
* Update README.md iOS setup instructions

## 2.0.0
* Bug fix for iOS share extension not working in certain scenarios
* Update example app dependencies
* Update plugin dependencies
* Update README.md example code
* Update plugin iOS code


## 1.1.2
* Add support for Apple Privacy Manifest #58


## 1.1.1
* Fixed iOS issue #41
* Update android target SDK to 34
* Update app build.gradle

