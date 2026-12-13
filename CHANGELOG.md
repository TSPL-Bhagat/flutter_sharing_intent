# Changelog
All notable changes to this project will be documented in this file.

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

