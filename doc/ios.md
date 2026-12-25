# iOS setup

[← Back to the README](../README.md)

`dart run flutter_sharing_intent:setup` does steps 1 to 6 for you (see the [Quick start](../README.md#quick-start)). This page is the full reference and the manual route.
To remove it again, run `dart run flutter_sharing_intent:setup --undo`.

## iOS setup

iOS shares through a *Share Extension*: a small separate target that copies the content into an App
Group, then opens your app. The plugin ships the extension's code, so there is nothing to copy.

New Flutter apps use **Swift Package Manager (SPM)**, not CocoaPods, so the steps below need no
Podfile. If your app still uses CocoaPods, see [Using CocoaPods instead](#using-cocoapods-instead).
Requires Flutter 3.38 or newer and iOS 13+ (Xcode 27 needs an iOS 15+ deployment target).

Flutter uses SPM by default since 3.44. Flutter 3.38 to 3.43 uses CocoaPods unless you turned SPM on, and this
plugin needs Flutter 3.41 or newer for SPM.

#### 1. Create the Share Extension

Done by `dart run flutter_sharing_intent:setup` (steps 1 to 6). By hand, in Xcode: **File → New → Target → Share Extension**, name it e.g. `Share Extension`, and choose
**Language: Swift** (the plugin's `FSIShareViewController` is Swift; an Objective-C extension cannot subclass it).
Give Runner and the extension the same deployment target.

#### 2. Register the URL scheme in [ios/Runner/Info.plist](../example/ios/Runner/Info.plist)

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

#### 5. Configure [ios/Share Extension/Info.plist](../example/ios/Share%20Extension/Info.plist)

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

<details>
<summary><b>More Info.plist options: App Store version keys, accept only PDFs or audio, the "Post" sheet</b></summary>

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

</details>

#### 6. Make `ShareViewController` inherit `FSIShareViewController`

Replace the generated [ios/Share Extension/ShareViewController.swift](../example/ios/Share%20Extension/ShareViewController.swift):

```swift
// If you get a `no such module 'flutter_sharing_intent'` error, go to Build Phases of your
// Runner target and move `Embed Foundation Extension` above `Thin Binary`.

import flutter_sharing_intent

class ShareViewController: FSIShareViewController {

    // Return false to keep the share sheet open and redirect only when the user taps "Post".
    // override func shouldAutoRedirect() -> Bool { false }
}
```

#### 7. Forward the URL in your [ios/Runner/AppDelegate.swift](../example/ios/Runner/AppDelegate.swift)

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

<details>
<summary><b>Optional: contacts, titles and "Open in" (iOS)</b></summary>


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

</details>

### Using CocoaPods instead

<details>
<summary><b>Show the CocoaPods steps</b></summary>


Only for apps that still build with CocoaPods (Flutter's `enable-swift-package-manager: false` opt-out,
which the Flutter team discourages and plans to remove). Instead of step 3, add the extension to your
[ios/Podfile](../example/ios/Podfile):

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

</details>
