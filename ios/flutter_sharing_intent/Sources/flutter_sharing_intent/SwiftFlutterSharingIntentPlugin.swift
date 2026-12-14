import Flutter
import UIKit
import UniformTypeIdentifiers

public class SwiftFlutterSharingIntentPlugin: NSObject, FlutterStreamHandler, FlutterPlugin, FlutterSceneLifeCycleDelegate {
    static let kEventsChannelMedia = "\(kAppChannel)/events-sharing";
    
    private var initialSharing: [SharingFile]? = nil
    private var latestSharing: [SharingFile]? = nil
    
    
    private var eventSinkMedia: FlutterEventSink? = nil;
    // Singleton is required for calling functions directly from AppDelegate
    // - it is required if the developer is using also another library, which requires to call "application(_:open:options:)"
    // -> see Example app
    public static let instance = SwiftFlutterSharingIntentPlugin()

    
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: kAppChannel,binaryMessenger:registrar.messenger())

        registrar.addMethodCallDelegate(instance, channel: channel)

        let chargingChannelMedia = FlutterEventChannel(name: kEventsChannelMedia, binaryMessenger: registrar.messenger())
        chargingChannelMedia.setStreamHandler(instance)


        // `addApplicationDelegate` is marked unavailable to app extensions, and the Share Extension
        // target links this plugin too. Calling it by selector keeps the module compiling when the
        // extension uses "Require Only App-Extension-Safe API = YES". (The plugin is never registered
        // inside the extension itself; this only has to compile there.)
        let addDelegate = NSSelectorFromString("addApplicationDelegate:")
        if (registrar as AnyObject).responds(to: addDelegate) {
            _ = (registrar as AnyObject).perform(addDelegate, with: instance)
        }
        // addSceneDelegate is part of FlutterPluginRegistrar (requires Flutter >=3.3.0 with UIScene support on iOS 13+)
        registrar.addSceneDelegate(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        
        switch call.method {
        case "getInitialSharing":
            FSILogger.shared.log("getInitialSharing: returning \(self.initialSharing?.count ?? 0) item(s)", tag: "Plugin")
            let initial = self.initialSharing
            result(toJson(data: initial));
            /// Clear cache data to send only once
            self.initialSharing = nil
            // The cached stream copy is the same data as the launch share, so drop it with
            // it. Without launch data, keep it: a newer share must not be lost here.
            if initial != nil { self.latestSharing = nil }

        case "reset":
            self.initialSharing = nil
            self.latestSharing = nil
            result(nil);

        case "getPlatformVersion" :
            result("iOS " + UIDevice.current.systemVersion);

        case "getDebugLogs":
            result(FSILogger.shared.readAll())

        case "clearDebugLogs":
            FSILogger.shared.clear()
            result(nil)

        case "shareDebugLogs":
            presentShareSheetForLogs(result: result)

        default:
            result(FlutterMethodNotImplemented);
        }
    }

    private func presentShareSheetForLogs(result: @escaping FlutterResult) {
        guard let fileURL = FSILogger.shared.fileURLForSharing,
              FileManager.default.fileExists(atPath: fileURL.path) else {
            result(FlutterError(code: "NO_LOGS", message: "No debug logs to share yet", details: nil))
            return
        }
        guard let topVC = Self.topViewController() else {
            result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Could not find a view controller to present the share sheet from", details: nil))
            return
        }
        let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = topVC.view
            popover.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 0, height: 0)
        }
        topVC.present(activityVC, animated: true, completion: nil)
        result(nil)
    }

    private static func topViewController() -> UIViewController? {
        // `UIApplication.shared` is unavailable to extensions at compile time (see `register`).
        let keyWindow = fsiSharedApplication()?.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
    
    // By Adding bundle id to prefix, we will ensure that the correct app will be openned
    public func hasSameSchemePrefix(url: URL?) -> Bool {
        if let url = url, let appDomain = Bundle.main.bundleIdentifier {
            return url.absoluteString.hasPrefix("\(kSchemePrefix)-\(appDomain)")
        }
        return false
    }
    
    // This is the function called on app startup with a shared link if the app had been closed already.
    // It is called as the launch process is finishing and the app is almost ready to run.
    // If the URL includes the module's ShareMedia prefix, then we process the URL and return true if we know how to handle that kind of URL or false if the app is not able to.
    // If the URL does not include the module's prefix, we must return true since while our module cannot handle the link, other modules might be and returning false can prevent
    // them from getting the chance to.
    // Reference: https://developer.apple.com/documentation/uikit/uiapplicationdelegate/1622921-application
    public func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [AnyHashable : Any] = [:]) -> Bool {
        FSILogger.shared.log("didFinishLaunchingWithOptions: hasUrlKey=\(launchOptions[UIApplication.LaunchOptionsKey.url] != nil) hasActivityKey=\(launchOptions[UIApplication.LaunchOptionsKey.userActivityDictionary] != nil)", tag: "Plugin")
        if let url = launchOptions[UIApplication.LaunchOptionsKey.url] as? URL {
            if (hasSameSchemePrefix(url: url)) {
                return handleUrl(url: url, setInitialData: true)
            }
            _ = handleOpenInFiles([url], setInitialData: true)
            return true
        } else if let activityDictionary = launchOptions[UIApplication.LaunchOptionsKey.userActivityDictionary] as? [AnyHashable: Any] {
            // Handle multiple URLs shared in
            for key in activityDictionary.keys {
                if let userActivity = activityDictionary[key] as? NSUserActivity {
                    if let url = userActivity.webpageURL {
                        if (hasSameSchemePrefix(url: url)) {
                            return handleUrl(url: url, setInitialData: true)
                        }
                        return true
                    }
                }
            }
        }
        // No launch URL / user activity was delivered — most commonly because the
        // Share Extension's hand-off via NSExtensionContext.open(_:) was dropped by
        // the system (a known iOS reliability issue with custom URL schemes; see
        // FSILogger "open(url:) success=false" entries). The extension already wrote
        // the shared payload to the App Group store regardless of whether the
        // redirect succeeded, so check for it directly instead of depending on the
        // unreliable URL-based hand-off.
        return handleUrl(url: nil, setInitialData: true)
    }

    // Fallback for the warm-resume case: the host app was merely backgrounded
    // (not cold-launched) when the extension tried to hand off, so
    // didFinishLaunchingWithOptions never fires. If the URL hand-off also failed,
    // check the App Group store again once the user brings the app back to the
    // foreground themselves.
    public func applicationDidBecomeActive(_ application: UIApplication) {
        _ = handleUrl(url: nil, setInitialData: false)
    }
    
    // This is the function called on resuming the app from a shared link.
    // It handles requests to open a resource by a specified URL. Returning true means that it was handled successfully, false means the attempt to open the resource failed.
    // If the URL includes the module's ShareMedia prefix, then we process the URL and return true if we know how to handle that kind of URL or false if we are not able to.
    // If the URL does not include the module's prefix, then we return false to indicate our module's attempt to open the resource failed and others should be allowed to.
    // Reference: https://developer.apple.com/documentation/uikit/uiapplicationdelegate/1623112-application
    public func application(_ application: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
        FSILogger.shared.log("application(open:) url=\(url.absoluteString) hasSameSchemePrefix=\(hasSameSchemePrefix(url: url))", tag: "Plugin")
        if (hasSameSchemePrefix(url: url)) {
            return handleUrl(url: url, setInitialData: false)
        }
        return handleOpenInFiles([url], setInitialData: false)
    }
    
    // This function is called by other modules like Firebase DeepLinks.
    // It tells the delegate that data for continuing an activity is available. Returning true means that our module handled the activity and that others do not have to. Returning false tells
    // iOS that our app did not handle the activity.
    // If the URL includes the module's ShareMedia prefix, then we process the URL and return true if we know how to handle that kind of URL or false if we are not able to.
    // If the URL does not include the module's prefix, then we must return false to indicate that this module did not handle the prefix and that other modules should try to.
    // Reference: https://developer.apple.com/documentation/uikit/uiapplicationdelegate/1623072-application
    public func application(_ application: UIApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([Any]) -> Void) -> Bool {
        if let url = userActivity.webpageURL {
            if (hasSameSchemePrefix(url: url)) {
                return handleUrl(url: url, setInitialData: true)
            }
        }
        return false
    }

    // MARK: - UIScene lifecycle
    // Mirrors the AppDelegate hooks above for hosts that have migrated to
    // UISceneDelegate. See https://docs.flutter.dev/to/uiscene-migration

    // FlutterSceneLifeCycleDelegate methods must return Bool to signal that the
    // URL/activity has been handled, otherwise FlutterSceneDelegate will forward
    // it to the engine's deep-link channel.

    // connectionOptions is nullable per FlutterSceneLifeCycleDelegate protocol (another plugin
    // may have already consumed it, in which case it arrives as nil).
    //
    // Return true ONLY when this connection carried our own share URL. Flutter treats true as
    // "a plugin handled it" and then skips deep linking for the connection, so claiming
    // unrelated URLs (universal links, widget URLs) or a plain launch would silently break the
    // host app's cold-start routing.
    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        guard let connectionOptions = connectionOptions else { return false }
        for urlContext in connectionOptions.urlContexts where hasSameSchemePrefix(url: urlContext.url) {
            return handleUrl(url: urlContext.url, setInitialData: true)
        }
        for userActivity in connectionOptions.userActivities {
            if let url = userActivity.webpageURL, hasSameSchemePrefix(url: url) {
                return handleUrl(url: url, setInitialData: true)
            }
        }
        // "Open in" a file (Files app, another app's share sheet) on a cold start.
        return handleOpenInFiles(connectionOptions.urlContexts.map { $0.url }, setInitialData: true)
    }

    // Scene counterpart of applicationDidBecomeActive: once a host app adopts
    // UIScene, UIApplicationDelegate.applicationDidBecomeActive is no longer
    // called, so the App Group fallback would never run on a warm resume.
    public func sceneDidBecomeActive(_ scene: UIScene) {
        _ = handleUrl(url: nil, setInitialData: false)
    }

    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        for urlContext in URLContexts {
            if hasSameSchemePrefix(url: urlContext.url) {
                return handleUrl(url: urlContext.url, setInitialData: false)
            }
        }
        return handleOpenInFiles(URLContexts.map { $0.url }, setInitialData: false)
    }

    public func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
        if let url = userActivity.webpageURL, hasSameSchemePrefix(url: url) {
            return handleUrl(url: url, setInitialData: true)
        }
        return false
    }

    private func handleUrl(url: URL?, setInitialData: Bool) -> Bool {
           FSILogger.shared.log("handleUrl: url=\(url?.absoluteString ?? "nil") setInitialData=\(setInitialData)", tag: "Plugin")
           let resolvedGroupId = fsiAppGroupId()
           let userDefaults = UserDefaults(suiteName: resolvedGroupId)
           FSILogger.shared.log("handleUrl: appGroupId=\(resolvedGroupId) ud=\(userDefaults != nil ? "ok" : "NIL")", tag: "Plugin")

           let message = userDefaults?.string(forKey: kUserDefaultsMessageKey)
           if let json = userDefaults?.object(forKey: kUserDefaultsKey) as? Data {
               let sharedArray = decode(data: json)
               FSILogger.shared.log("handleUrl: decoded \(sharedArray.count) item(s) from \(json.count) bytes", tag: "Plugin")
               let sharedMediaFiles: [SharingFile] = sharedArray.compactMap {
                   guard let value = $0.type == .text || $0.type == .url ? $0.value
                           : getAbsolutePath(for: $0.value) else {
                       return nil
                   }

                   return SharingFile(
                    value: value,
                       mimeType: $0.mimeType,
                       thumbnail: getAbsolutePath(for: $0.thumbnail),
                       duration: $0.duration,
                       type: $0.type,
                       message: message,
                       title: $0.title,
                       target: $0.target
                   )
               }
               publish(sharedMediaFiles, setInitialData: setInitialData)

               // Clear the App Group entry now that it has been delivered, so an
               // unrelated future launch (e.g. applicationDidBecomeActive firing on
               // every foreground) doesn't keep redelivering the same stale share.
               userDefaults?.removeObject(forKey: kUserDefaultsKey)
               userDefaults?.removeObject(forKey: kUserDefaultsMessageKey)
           } else {
               FSILogger.shared.log("handleUrl: no data found under key '\(kUserDefaultsKey)' in App Group store", tag: "Plugin")
           }
           return true
       }
    
    // Hands shared files to Dart: kept for getInitialSharing() when asked, sent to a listening stream
    // at once, otherwise kept until the first listener arrives.
    private func publish(_ files: [SharingFile], setInitialData: Bool) {
        latestSharing = files
        if setInitialData {
            initialSharing = latestSharing
        }
        if let sink = eventSinkMedia {
            sink(toJson(data: latestSharing))
            // Delivered; don't replay it if the Dart side re-subscribes later.
            latestSharing = nil
        }
    }

    // MARK: - "Open in" files
    // A file handed to the app by the Files app or another app's "Open in" / share sheet arrives as a
    // file:// URL. It is only treated as a share when the host app declares it opens documents
    // (`CFBundleDocumentTypes` in Info.plist), so apps that never asked for files are not affected.
    // Returns true only when at least one file was taken.
    private func handleOpenInFiles(_ urls: [URL], setInitialData: Bool) -> Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") != nil else { return false }
        let files = urls.filter { $0.isFileURL }.compactMap { copyOpenedFile($0) }
        guard !files.isEmpty else { return false }
        FSILogger.shared.log("handleOpenInFiles: \(files.count) file(s)", tag: "Plugin")
        publish(files, setInitialData: setInitialData)
        return true
    }

    // The file belongs to another app (security-scoped), so it is copied into this app's cache, in
    // its own folder, under a sanitised name; the original is never modified.
    private func copyOpenedFile(_ url: URL) -> SharingFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches
            .appendingPathComponent("FSIShares", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let target = dir.appendingPathComponent(fsiSanitizedFileName(url.lastPathComponent) ?? UUID().uuidString)
        guard fsiIsDirectChild(target, of: dir) else { return nil }

        var copied = false
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: readable, to: target)
                copied = true
            } catch {
                FSILogger.shared.log("copyOpenedFile: \(error)", tag: "Plugin")
            }
        }
        if let coordinationError = coordinationError {
            FSILogger.shared.log("copyOpenedFile coordination error: \(coordinationError)", tag: "Plugin")
        }
        guard copied else { return nil }

        let mime = target.mimeType()
        return SharingFile(value: target.absoluteString, mimeType: mime, thumbnail: nil, duration: nil,
                           type: Self.sharingType(for: target, mime: mime), isViewAction: true)
    }

    private static func sharingType(for url: URL, mime: String) -> SharingFileType {
        if mime == "text/vcard" || mime == "text/x-vcard" { return .contact }
        guard #available(iOS 14.0, *), let type = UTType(filenameExtension: url.pathExtension) else { return .file }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        return .file
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        guard let argument = arguments as? String else {
            return FlutterError.init(code: "INVALID_ARGUMENT", message: "Invalid argument passed", details: nil);
        }
        if (argument == "sharing" || argument == "text") {
            eventSinkMedia = events;
            if let pending = latestSharing {
                events(toJson(data: pending))
                // Delivered; a later re-subscription must not replay it.
                // (initialSharing is kept so getInitialSharing() still works.)
                latestSharing = nil
            }
        } else {
            return FlutterError.init(code: "NO_SUCH_ARGUMENT", message: "No such argument\(String(describing: arguments))", details: nil);
        }
        return nil;
    }
    
    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        if (arguments as! String? == "sharing" || arguments as! String? == "text" ) {
            eventSinkMedia = nil;
        }  else {
            return FlutterError.init(code: "NO_SUCH_ARGUMENT", message: "No such argument as \(String(describing: arguments))", details: nil);
        }
        return nil;
    }
    
    // The Share Extension always copies shared files into the App Group and stores
    // `URL.absoluteString`, which is percent-encoded ("My%20File.pdf"). Decode it
    // through URL so the returned path really exists. Text / URL items never get here.
    private func getAbsolutePath(for identifier: String?) -> String? {
        guard let identifier = identifier else { return nil }
        if identifier.hasPrefix("file://") {
            if let path = URL(string: identifier)?.path, !path.isEmpty { return path }
            let stripped = identifier.replacingOccurrences(of: "file://", with: "")
            return stripped.removingPercentEncoding ?? stripped
        }
        return identifier.hasPrefix("/") ? identifier : nil
    }

    private func decode(data: Data) -> [SharingFile] {
        do {
            return try JSONDecoder().decode([SharingFile].self, from: data)
        } catch {
            FSILogger.shared.log("decode: failed to decode shared payload: \(error)", tag: "Plugin")
            return []
        }
    }
    
    private func toJson(data: [SharingFile]?) -> String? {
        if data == nil {
            return nil
        }
        // Never trap on an encoding problem: a bad payload must not crash the host app.
        guard let encodedData = try? JSONEncoder().encode(data),
              let json = String(data: encodedData, encoding: .utf8) else {
            FSILogger.shared.log("toJson: failed to encode \(data?.count ?? 0) item(s)", tag: "Plugin")
            return nil
        }
        return json
    }
}

/// The running `UIApplication`, found by selector so this file also compiles for app extensions,
/// where `UIApplication.shared` is marked unavailable.
func fsiSharedApplication() -> UIApplication? {
    let selector = NSSelectorFromString("sharedApplication")
    guard UIApplication.responds(to: selector) else { return nil }
    return UIApplication.perform(selector)?.takeUnretainedValue() as? UIApplication
}
