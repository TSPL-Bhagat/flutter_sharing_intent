# Troubleshooting

[← Back to the README](../README.md)

Common build and share-sheet problems, by platform.

## Troubleshooting

* Error: `Unable to resolve module dependency: 'flutter_sharing_intent'` / No such module 'flutter_sharing_intent'
  * Swift Package Manager (default): the **Share Extension** target is not linked to the plugin. Do [step 3](ios.md#3-link-the-plugin-into-the-share-extension).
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
  * Add the two version keys to the Share Extension's Info.plist (see [iOS setup, step 5](ios.md#5-configure-iosshare-extensioninfoplist)).

* The app never appears in the iOS share sheet
  * In Runner → **Build Phases → Embed Foundation Extensions**, make sure **"Copy only when installing" is unchecked** (checked, the extension is left out of Debug and Profile builds).
  * Check the extension's `NSExtensionActivationRule` (and `NSExtensionActivationDictionaryVersion`), and that the extension and Runner share the App Group.

* Error (Xcode): API unavailable in app extensions / "Require Only App-Extension-Safe API"
  * The plugin compiles for app extensions (it avoids `UIApplication.shared`), so you can keep **Require Only App-Extension-Safe API = YES** on the Share Extension target.

* Error (Xcode, CocoaPods only): `'Flutter/Flutter.h' file not found`
  * This usually means `use_frameworks!` is missing from your `ios/Podfile`. The plugin requires dynamic frameworks.
  * Fix: Add `use_frameworks!` inside the `target 'Runner' do` block in your `ios/Podfile` (see the Podfile snippet in [Using CocoaPods instead](ios.md#using-cocoapods-instead)), then run `pod install` again.

* Error (Xcode 27): `The iOS deployment target 'IPHONEOS_DEPLOYMENT_TARGET' is set to 13.0/14.0, but the range of supported deployment target versions is 15.0 to ...`
  * Fix: set the iOS deployment target of **Runner** and **Share Extension** to 15.0 or higher (Build Settings → Deployment). With CocoaPods also raise the Podfile platform and add the `post_install` snippet from [Using CocoaPods instead](ios.md#using-cocoapods-instead).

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
  * Check the crash report for `UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`: your app has not adopted the UIScene lifecycle, which newer iOS versions enforce. Do [step 8](ios.md#8-uiscene-lifecycle-required-on-newer-ios).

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
