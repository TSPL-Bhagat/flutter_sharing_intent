import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

/// macOS: files the user opens with the app ("Open With", dropping a file on the Dock icon,
/// `open -a MyApp file.pdf`) are delivered like a share. The app must declare the file types it
/// opens (`CFBundleDocumentTypes` in Info.plist). URLs of other kinds (the app's own deep links)
/// are left to whoever handles them.
public class FlutterSharingIntentMacOSPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, FlutterAppLifecycleDelegate {
    private static let channelName = "flutter_sharing_intent"
    private static let eventsName = "flutter_sharing_intent/events-sharing"

    private var initialSharing: [[String: Any]]?
    private var latestSharing: [[String: Any]]?
    private var eventSink: FlutterEventSink?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = FlutterSharingIntentMacOSPlugin()
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger)
        registrar.addMethodCallDelegate(instance, channel: channel)
        FlutterEventChannel(name: eventsName, binaryMessenger: registrar.messenger).setStreamHandler(instance)
        registrar.addApplicationDelegate(instance)
    }

    // MARK: - Method channel
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getInitialSharing":
            let initial = initialSharing
            result(Self.json(initial))
            // Hand the launch content out once; its cached stream copy is the same data.
            initialSharing = nil
            if initial != nil { latestSharing = nil }
        case "reset":
            initialSharing = nil
            latestSharing = nil
            result(nil)
        case "getPlatformVersion":
            result("macOS " + ProcessInfo.processInfo.operatingSystemVersionString)
        case "getDebugLogs":
            result("")
        case "clearDebugLogs":
            result(nil)
        case "shareDebugLogs":
            result(FlutterError(code: "UNSUPPORTED", message: "Debug logs are not collected on macOS", details: nil))
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Opened files
    // Called by the app delegate for "Open With", Dock drops and `open`. Return true only for
    // files, so deep links meant for other plugins stay with them.
    public func handleOpen(_ urls: [URL]) -> Bool {
        let files = urls.filter { $0.isFileURL }.map { Self.item(for: $0) }
        guard !files.isEmpty else { return false }
        latestSharing = files
        // Before the first stream listener there is no way to tell a launch from a later open,
        // so the content is also kept for getInitialSharing().
        if eventSink == nil { initialSharing = files }
        if let sink = eventSink {
            sink(Self.json(files))
            latestSharing = nil
        }
        return true
    }

    private static func item(for url: URL) -> [String: Any] {
        let ext = url.pathExtension.lowercased()
        var type = 4 // file
        if imageExtensions.contains(ext) { type = 2 }
        else if videoExtensions.contains(ext) { type = 3 }
        else if ext == "vcf" { type = 7 } // contact; the numbers match SharedMediaType in Dart
        var item: [String: Any] = ["value": url.path, "type": type, "isViewAction": true]
        if let mime = mimeType(for: url) { item["mimeType"] = mime }
        return item
    }

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "heic", "heif", "tif", "tiff", "svg"]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm", "3gp"]

    private static func mimeType(for url: URL) -> String? {
        if #available(macOS 11.0, *) {
            return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
        }
        return nil
    }

    // MARK: - Event channel
    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        if let pending = latestSharing {
            events(Self.json(pending))
            latestSharing = nil
        }
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }

    private static func json(_ items: [[String: Any]]?) -> String? {
        guard let items = items,
              let data = try? JSONSerialization.data(withJSONObject: items),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }
}
