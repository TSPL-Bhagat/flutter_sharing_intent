// FSIShareViewController.swift
// Merged, optimized controller with all FSI features preserved
// Uses model name `SharingFile` (same fields as SharedMediaFile) where `value` = path

import AVFoundation
import MobileCoreServices
import Social
import UIKit
import UniformTypeIdentifiers

public let kSchemePrefix = "SharingMedia"
public let kUserDefaultsKey = "SharingKey"
public let kUserDefaultsMessageKey = "SharingMessageKey"
public let kAppGroupIdKey = "AppGroupId"
public let kAppChannel = "flutter_sharing_intent"
// Optional Info.plist keys of the Share Extension (see README).
public let kShareTargetKey = "FSIShareTarget"      // String: names this extension in SharedFile.target
public let kOpenHostAppKey = "FSIOpenHostApp"      // Bool (default true): false = save and close, don't open the app

/// Bundle id of the host app. Inside the Share Extension (`<host>.<extension>`)
/// that is the extension's id minus its last component; in the app itself it is
/// simply the bundle id.
func fsiHostBundleIdentifier() -> String {
    let id = Bundle.main.bundleIdentifier ?? ""
    guard Bundle.main.bundlePath.hasSuffix(".appex"), let dot = id.lastIndex(of: ".") else { return id }
    return String(id[..<dot])
}

/// App Group shared by the host app and its Share Extension.
///
/// Defaults to `group.<host bundle id>`, so most apps need no configuration. An
/// `AppGroupId` Info.plist entry overrides it (flavors, custom ids). An empty or
/// unresolved value (e.g. `$(CUSTOM_GROUP_ID)` with no such build setting)
/// counts as "not set" instead of silently breaking the hand-off.
func fsiAppGroupId() -> String {
    if let custom = (Bundle.main.object(forInfoDictionaryKey: kAppGroupIdKey) as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
       !custom.isEmpty, !custom.hasPrefix("$(") {
        return custom
    }
    return "group.\(fsiHostBundleIdentifier())"
}

// @objc(FSIShareViewController)
@available(swift, introduced: 5.0)
open class FSIShareViewController: SLComposeServiceViewController {
    // MARK: - Config
    // Public so a subclass (or the host's own code in the extension) can read where the shared
    // files are stored.
    public private(set) var hostAppBundleIdentifier: String = ""
    public private(set) var appGroupId: String = ""

    /// The App Group container the shared files are copied into (`<container>/FSIShares/<uuid>/`),
    /// or nil when the App Group is not configured.
    public var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId)
    }

    // Every shared file is copied into <App Group>/FSIShares/<uuid>/<name>.
    // A folder per file means two files with the same name can never overwrite
    // each other. Folders older than `staleShareAge` are removed on the next share.
    private let shareFolderName = "FSIShares"
    private let staleShareAge: TimeInterval = 7 * 24 * 60 * 60

    // Results
    private var sharedMedia: [SharingFile] = []

    // Attachment callbacks arrive on arbitrary queues, concurrently. Each one
    // writes only its own slot of `results`, under `resultsLock`, which also keeps
    // the original attachment order.
    private let resultsLock = NSLock()
    private var results: [SharingFile?] = []
    private var hadLoadError = false

    // viewDidAppear can fire more than once (e.g. after an alert is dismissed).
    private var didStartProcessing = false

    // The hand-off to the host app finishes exactly once (main thread only).
    private var redirectFinished = false

    // Progress overlay. Item/byte counters are written from the copy threads under
    // `progressLock`; the overlay itself is only touched on the main thread.
    private var progressView: FSIProgressView?
    private let progressLock = NSLock()
    private var totalItems = 0
    private var finishedItems = 0
    private var totalBytes: Int64 = 0
    private var copiedBytes: Int64 = 0
    private var shownFraction: Float = 0
    private let shownFractionLock = NSLock()

    // Debug
    private let debugLogs = false

    // MARK: - Lifecycle
    open override func viewDidLoad() {
        super.viewDidLoad()
        loadIds()
    }

    // The share sheet normally shows the compose card (text field, "Post" button) while the
    // attachments are processed, which flashes for a moment before the app opens. When the
    // extension redirects automatically there is nothing for the user to type, so the card is kept
    // invisible; the "Preparing…" overlay (long copies) or an error alert make it visible again.
    // Override to return false to always show the compose card.
    open var hidesComposeSheet: Bool {
        return shouldAutoRedirect()
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if hidesComposeSheet { setComposeSheetVisible(false) }
    }

    private func setComposeSheetVisible(_ visible: Bool) {
        let alpha: CGFloat = visible ? 1 : 0
        view.alpha = alpha
        navigationController?.view.alpha = alpha
    }

    open override func isContentValid() -> Bool {
        return true
    }

    // Override this method to return false if you don't want to redirect
    // to the host app automatically once the attachments are processed.
    // When false, the share compose UI stays visible and redirection
    // happens only when the user taps "Post". Default is true.
    open func shouldAutoRedirect() -> Bool {
        return true
    }

    // Name of this share target, delivered to Dart as SharedFile.target. An app with several Share
    // Extensions gives each its own `FSIShareTarget` Info.plist string (or overrides this property).
    open var shareTarget: String? {
        let value = (Bundle.main.object(forInfoDictionaryKey: kShareTargetKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false && value?.hasPrefix("$(") == false) ? value : nil
    }

    // true (default): after saving, open the host app. false: save the content and close the share
    // sheet, leaving the user where they were. The app delivers it the next time it is on screen.
    // Set the `FSIOpenHostApp` Info.plist boolean to NO, or override this property.
    open var opensHostApp: Bool {
        return (Bundle.main.object(forInfoDictionaryKey: kOpenHostAppKey) as? Bool) ?? true
    }

    // Large files (a long video) take a while to copy, so the share sheet shows a
    // "Preparing…" overlay with a progress bar. Return false to turn it off.
    open var showsProgress: Bool {
        return true
    }

    // Text of the overlay. `completed` of `total` files are done. Override to localize.
    open func progressMessage(completed: Int, total: Int) -> String {
        if total <= 1 { return "Preparing…" }
        return "Preparing \(min(completed + 1, total)) of \(total)…"
    }

    // iOS gives Share Extensions no supported way to open their containing app, and
    // NSExtensionContext.open(_:) is not honoured for them on recent iOS versions. The plugin
    // therefore also tries to reach UIApplication through the responder chain. Return false
    // to skip that attempt (for example if your App Store review does not accept it).
    open var usesResponderChainOpen: Bool {
        return true
    }

    // Shown when the system would not open the host app. The shared content is already saved
    // in the App Group and the app delivers it the next time it is opened. Override to localize.
    open var hostAppNotOpenedMessage: String {
        return "Saved. Open the app to continue."
    }

    // Called when the host app could not be opened automatically. The default tells the user
    // where their content went and closes the share sheet when they tap OK.
    open func hostAppDidNotOpen() {
        setComposeSheetVisible(true)
        let alert = UIAlertController(title: nil, message: hostAppNotOpenedMessage, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.completeAndExit()
        })
        present(alert, animated: true, completion: nil)
    }

    open override func didSelectPost() {
        if self.sharedMedia.isEmpty {
            if let text = self.contentText, !text.isEmpty {
                self.sharedMedia.append(
                    SharingFile(value: text, thumbnail: nil, duration: nil, type: .text)
                )
                self.saveAndRedirect(message: text)
                return
            }
            self.completeAndExit()
        } else {
            // Text the user typed in the compose box travels with the files (SharedFile.message).
            let typed = self.contentText?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.saveAndRedirect(message: (typed?.isEmpty == false) ? typed : nil)
        }
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Process attachments automatically on appear like original FSI
        processAttachments()
    }

    // MARK: - Load Ids
    private func loadIds() {
        hostAppBundleIdentifier = fsiHostBundleIdentifier()
        appGroupId = fsiAppGroupId()
        log("loaded host=\(hostAppBundleIdentifier) group=\(appGroupId)")
    }

    // MARK: - Attachment processing
    private func processAttachments() {
        guard !didStartProcessing else { return }
        didStartProcessing = true
        log("processAttachments: viewDidAppear fired")

        // Some apps hand over several NSExtensionItems, each with its own attachments.
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        // Each attachment remembers the title of the item it came with (Safari puts the page title
        // there, next to the link).
        let entries: [(provider: NSItemProvider, title: String?)] = items.flatMap { item in
            let title = fsiCleanTitle(item.attributedTitle?.string)
            return (item.attachments ?? []).map { (provider: $0, title: title) }
        }
        let attachments = entries.map { $0.provider }
        guard !attachments.isEmpty else {
            log("processAttachments: no attachments — completing")
            completeAndExit()
            return
        }

        log("processAttachments: \(attachments.count) attachment(s), types=\(attachments.map { $0.registeredTypeIdentifiers })")
        removeStaleShares()
        results = Array(repeating: nil, count: attachments.count)
        progressLock.lock()
        totalItems = attachments.count
        progressLock.unlock()
        scheduleProgressOverlay()

        // Use DispatchGroup to wait for async loads
        let group = DispatchGroup()
        let target = shareTarget
        for (index, entry) in entries.enumerated() {
            group.enter()
            loadAttachment(entry.provider) { [weak self] file in
                file?.title = entry.title
                file?.target = target
                self?.store(file, at: index)
                self?.itemFinished()
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.sharedMedia = self.results.compactMap { $0 }
            self.log("processAttachments: group.notify — sharedMedia.count=\(self.sharedMedia.count)")
            if !self.sharedMedia.isEmpty {
                // Auto-redirect to the host app unless the subclass opted out.
                // When opted out, keep the compose UI so the user can add a
                // message and tap "Post" (handled in didSelectPost).
                if self.shouldAutoRedirect() {
                    self.updateProgressOverlay(text: "Opening…", fraction: 1)
                    self.saveAndRedirect()
                } else {
                    self.hideProgressOverlay()
                    self.setComposeSheetVisible(true)
                }
            } else if self.hadLoadError {
                self.hideProgressOverlay()
                self.showErrorAndExit()
            } else {
                self.log("No shared media — stopping.")
                self.completeAndExit()
            }
        }
    }

    // MARK: - Progress overlay
    // Shown only when preparing takes longer than a moment, so quick text/URL shares
    // do not flash it.
    private func scheduleProgressOverlay() {
        guard showsProgress else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.progressView == nil, !self.redirectFinished else { return }
            self.progressLock.lock()
            let done = self.totalItems > 0 && self.finishedItems >= self.totalItems
            self.progressLock.unlock()
            if done { return }   // already finished: nothing to show
            // A long copy: show the card again so the progress overlay is visible.
            self.setComposeSheetVisible(true)
            let overlay = FSIProgressView(frame: self.view.bounds)
            self.view.addSubview(overlay)
            self.progressView = overlay
            self.refreshProgressOverlay()
        }
    }

    private func updateProgressOverlay(text: String, fraction: Float?) {
        DispatchQueue.main.async { [weak self] in
            self?.progressView?.update(text: text, fraction: fraction)
        }
    }

    private func hideProgressOverlay() {
        DispatchQueue.main.async { [weak self] in
            self?.progressView?.removeFromSuperview()
            self?.progressView = nil
        }
    }

    // Safe from any queue: reads the counters, then updates the overlay on the main thread.
    private func refreshProgressOverlay() {
        progressLock.lock()
        let finished = finishedItems
        let total = totalItems
        let bytesFraction: Float? = totalBytes > 0 ? Float(copiedBytes) / Float(totalBytes) : nil
        let itemsFraction: Float = total > 0 ? Float(finished) / Float(total) : 0
        progressLock.unlock()
        // Never move backwards, even when a later file adds its size to the total.
        shownFractionLock.lock()
        shownFraction = max(shownFraction, bytesFraction.map { max($0, itemsFraction) } ?? itemsFraction)
        let fraction = shownFraction
        shownFractionLock.unlock()
        updateProgressOverlay(text: progressMessage(completed: finished, total: total), fraction: fraction)
    }

    private func itemFinished() {
        progressLock.lock()
        finishedItems += 1
        progressLock.unlock()
        refreshProgressOverlay()
    }

    // Called by copyFile: `total` bytes are about to be copied.
    private func copyStarted(total: Int64) {
        progressLock.lock()
        totalBytes += total
        progressLock.unlock()
    }

    // Called by copyFile with the bytes copied since the last call.
    private func copyAdvanced(by delta: Int64) {
        guard delta > 0 else { return }
        progressLock.lock()
        copiedBytes += delta
        progressLock.unlock()
        refreshProgressOverlay()
    }

    // Safe to call from any queue.
    private func store(_ file: SharingFile?, at index: Int) {
        resultsLock.lock()
        defer { resultsLock.unlock() }
        results[index] = file
    }

    private func markLoadError() {
        resultsLock.lock()
        defer { resultsLock.unlock() }
        hadLoadError = true
    }

    // Loads one attachment and reports the resulting file (nil when it can't be
    // read or isn't supported). A failing attachment never blocks the others.
    private func loadAttachment(_ provider: NSItemProvider, completion: @escaping (SharingFile?) -> Void) {
        // Use loadFileRepresentation for images so that Photos-library assets and transient
        // screenshot files (e.g. freshly taken screenshots on iOS 16+) are
        // materialised to a readable file:// URL before we try to copy them.
        // loadItem can return a ph:// or other non-file URL that FileManager
        // cannot copy. The copy must happen inside the handler: the system
        // deletes the temporary file as soon as it returns.
        // A contact card (what the Contacts app shares) also conforms to public.text, so it must
        // be recognised before the text branch.
        if provider.isContact {
            provider.loadFileRepresentation(forTypeIdentifier: UType.vcard) { [weak self] url, error in
                guard let self = self else { completion(nil); return }
                if let error = error { self.log("contact load error: \(error)"); self.markLoadError() }
                completion(url.flatMap { self.handleContactItem(url: $0, suggestedName: provider.suggestedName) })
            }
            return
        }

        if provider.isImage {
            provider.loadFileRepresentation(forTypeIdentifier: UType.image) { [weak self] url, error in
                guard let self = self else { completion(nil); return }
                if let url = url, let file = self.handleImageItem(url: url) {
                    completion(file)
                    return
                }
                if let error = error { self.log("image file load error: \(error)") }
                // An image that only exists in memory (an unsaved screenshot, a UIImage handed over
                // by the sender) has no file to copy: ask for the object itself.
                provider.loadItem(forTypeIdentifier: UType.image, options: nil) { data, error in
                    if let error = error { self.log("image item load error: \(error)"); self.markLoadError() }
                    completion(self.handleInMemoryImage(data))
                }
            }
            return
        }

        if provider.isMovie {
            loadItem(provider, type: UType.movie, completion: completion) { self.handleVideoItem(data: $0) }
            return
        }

        if provider.isFile {
            loadItem(provider, type: UType.fileURL, completion: completion) { self.handleFileItem(data: $0, provider: provider) }
            return
        }

        if provider.isURL {
            loadItem(provider, type: UType.url, completion: completion) { self.handleUrlItem(data: $0) }
            return
        }

        // A provider can offer a file type AND plain text for the same item (Acrobat's "Send a copy"
        // offers com.adobe.pdf next to a text description). The real file wins over the text.
        if let binaryType = provider.binaryTypeIdentifier {
            loadItem(provider, type: binaryType, completion: completion) { self.handleFileItem(data: $0, provider: provider) }
            return
        }

        if provider.isText {
            let id = provider.hasItemConformingToTypeIdentifier(UType.plainText) ? UType.plainText : UType.text
            loadItem(provider, type: id, completion: completion) { self.handleTextItem(data: $0, provider: provider) }
            return
        }

        if provider.isData {
            loadItem(provider, type: UType.data, completion: completion) { self.handleFileItem(data: $0, provider: provider) }
            return
        }

        if provider.isItem {
            loadItem(provider, type: UType.item, completion: completion) { self.handleFileItem(data: $0, provider: provider) }
            return
        }

        // Unknown type: skip it
        log("Unknown provider type: \(provider.registeredTypeIdentifiers)")
        completion(nil)
    }

    private func loadItem(_ provider: NSItemProvider,
                          type: String,
                          completion: @escaping (SharingFile?) -> Void,
                          handler: @escaping (NSSecureCoding?) -> SharingFile?) {
        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] data, error in
            if let error = error {
                self?.log("loadItem(\(type)) error: \(error)")
                self?.markLoadError()
                completion(nil)
                return
            }
            completion(handler(data))
        }
    }

    // MARK: - Individual handlers (each returns the shared file, or nil on failure)
    private func handleTextItem(data: NSSecureCoding?, provider: NSItemProvider? = nil) -> SharingFile? {
        if let s = data as? String {
            return SharingFile(value: s, thumbnail: nil, duration: nil, type: .text)
        } else if let url = data as? URL {
            // A text-like FILE (.csv, .txt, .ics) is copied like any file. A file URL left as is
            // would point into the extension's sandbox, where the app cannot read it.
            if url.isFileURL { return handleFileItem(data: url as NSURL, provider: provider) }
            return SharingFile(value: url.absoluteString, thumbnail: nil, duration: nil, type: .url)
        } else if data is Data {
            return handleFileItem(data: data, provider: provider)
        }
        return nil
    }

    // A UIImage / raw image bytes with no file behind them: save as a PNG (or keep the bytes).
    private func handleInMemoryImage(_ data: NSSecureCoding?) -> SharingFile? {
        var bytes: Data?
        var ext = "png"
        if let image = data as? UIImage {
            bytes = image.pngData()
        } else if let raw = data as? Data {
            bytes = raw
            // Keep what the sender gave us; PNG and JPEG are recognised by their first bytes.
            if raw.starts(with: [0xFF, 0xD8, 0xFF]) { ext = "jpg" }
        } else if let url = data as? URL, url.isFileURL {
            return handleImageItem(url: url)
        }
        guard let payload = bytes,
              let dst = destinationURL(for: "Image_\(UUID().uuidString).\(ext)") else { return nil }
        do {
            try payload.write(to: dst)
            return SharingFile(value: dst.absoluteString, mimeType: ext == "jpg" ? "image/jpeg" : "image/png",
                               thumbnail: nil, duration: nil, type: .image)
        } catch {
            log("handleInMemoryImage write error: \(error)")
            return nil
        }
    }

    private func handleUrlItem(data: NSSecureCoding?) -> SharingFile? {
        if let url = data as? URL {
            return SharingFile(value: url.absoluteString, thumbnail: nil, duration: nil, type: .url)
        } else if let s = data as? String {
            return SharingFile(value: s, thumbnail: nil, duration: nil, type: .text)
        }
        return nil
    }

    private func handleImageItem(url: URL) -> SharingFile? {
        guard let dst = destinationURL(for: getFileName(from: url, type: .image)),
              copyFile(at: url, to: dst) else { return nil }
        return SharingFile(value: dst.absoluteString, mimeType: url.mimeType(), thumbnail: nil, duration: nil, type: .image)
    }

    private func handleContactItem(url: URL, suggestedName: String?) -> SharingFile? {
        // The system's temporary file often has a generic name; name the copy after the contact.
        var name = fsiSanitizedFileName(suggestedName) ?? fsiSanitizedFileName(url.lastPathComponent) ?? "contact"
        if !name.lowercased().hasSuffix(".vcf") { name += ".vcf" }
        guard let dst = destinationURL(for: name), copyFile(at: url, to: dst) else { return nil }
        return SharingFile(value: dst.absoluteString, mimeType: "text/vcard", thumbnail: nil, duration: nil, type: .contact)
    }

    private func handleVideoItem(data: NSSecureCoding?) -> SharingFile? {
        guard let url = data as? URL,
              let dst = destinationURL(for: getFileName(from: url, type: .video)),
              copyFile(at: url, to: dst) else { return nil }
        return getSharedMediaFile(forVideo: dst)
    }

    private func handleFileItem(data: NSSecureCoding?, provider: NSItemProvider? = nil) -> SharingFile? {
        if let url = data as? URL {
            guard let dst = destinationURL(for: getFileName(from: url, type: .file)),
                  copyFile(at: url, to: dst) else { return nil }
            let mime = url.mimeType()
            return SharingFile(value: dst.absoluteString, mimeType: mime, thumbnail: nil, duration: nil,
                               type: mime == "text/vcard" || mime == "text/x-vcard" ? .contact : .file)
        } else if let raw = data as? Data {
            // Bytes with no file behind them (a PDF or contact handed over in memory): give the copy
            // a real name and extension, from what the sender called it and what type it declared.
            let described = describe(provider)
            guard let dst = destinationURL(for: described.name) else { return nil }
            do {
                try raw.write(to: dst)
                return SharingFile(value: dst.absoluteString, mimeType: described.mime, thumbnail: nil, duration: nil,
                                   type: described.mime == "text/vcard" ? .contact : .file)
            } catch {
                log("handleFileItem write error: \(error)")
            }
        }
        return nil
    }

    // File name and mime type for in-memory data, from the provider's suggested name and its
    // registered type identifiers.
    private func describe(_ provider: NSItemProvider?) -> (name: String, mime: String) {
        var ext: String?
        var mime = "application/octet-stream"
        if #available(iOS 14.0, *) {
            for identifier in provider?.registeredTypeIdentifiers ?? [] {
                if let type = UTType(identifier), let e = type.preferredFilenameExtension {
                    ext = e
                    mime = type.preferredMIMEType ?? mime
                    break
                }
            }
        }
        var name = fsiSanitizedFileName(provider?.suggestedName) ?? "File_\(UUID().uuidString)"
        if let ext = ext, !name.lowercased().hasSuffix("." + ext.lowercased()) { name += "." + ext }
        return (name, mime)
    }

    private func saveAndRedirect(message: String? = nil) {
        let ud = UserDefaults(suiteName: appGroupId)
        log("saveAndRedirect: appGroupId=\(appGroupId) ud=\(ud != nil ? "ok" : "NIL — App Group container unreachable")")
        if !sharedMedia.isEmpty {
            // When the app is not opened, several shares can pile up before it is. Keep the
            // earlier ones instead of replacing them.
            var toSave = sharedMedia
            if !opensHostApp, let existing = ud?.object(forKey: kUserDefaultsKey) as? Data,
               let earlier = try? JSONDecoder().decode([SharingFile].self, from: existing) {
                toSave = earlier + sharedMedia
            }
            if let data = try? JSONEncoder().encode(toSave) {
                ud?.set(data, forKey: kUserDefaultsKey)
                log("saveAndRedirect: wrote \(data.count) bytes / \(sharedMedia.count) item(s) to UserDefaults")
            } else {
                log("saveAndRedirect: JSONEncoder().encode(sharedMedia) FAILED")
            }
        }
        ud?.set(message, forKey: kUserDefaultsMessageKey)
        let synced = ud?.synchronize()
        log("saveAndRedirect: synchronize()=\(String(describing: synced))")
        if !opensHostApp {
            // Saved; the app picks it up when it is next on screen. Nothing to open.
            log("saveAndRedirect: FSIOpenHostApp is off, closing without opening the app")
            hideProgressOverlay()
            completeAndExit()
            return
        }
        redirectToHostApp()
    }


    private func redirectToHostApp() {
        loadIds()
        let raw = "\(kSchemePrefix)-\(hostAppBundleIdentifier)://dataUrl=\(kUserDefaultsKey)"
        guard let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            log("redirectToHostApp error: addingPercentEncoding failed for \(raw)")
            completeAndExit()
            return
        }
        guard let url = URL(string: encoded) else { completeAndExit(); return }
        log("redirectToHostApp: url=\(url.absoluteString)")

        if #available(iOS 18.0, *) {
            // iOS 18+: the old openURL: selector is a no-op and Share Extensions are not
            // supported callers of NSExtensionContext.open(_:), so try both, in this order,
            // and tell the user if neither works. Every attempt is written to the debug log.
            openHostAppWithFallbacks(url)
        } else {
            // Earlier iOS versions: walk the responder chain to find an object that
            // responds to openURL: (typically UIApplication) and invoke it directly.
            let sel = sel_registerName("openURL:")
            var responder: UIResponder? = self
            while responder != nil {
                if responder?.responds(to: sel) ?? false { _ = responder?.perform(sel, with: url) }
                responder = responder?.next
            }
            extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        }
    }

    // Completes the share sheet once: closes it when the host app was opened, otherwise tells
    // the user the content is saved. Main thread only.
    private func finishRedirect(opened: Bool) {
        guard !redirectFinished else { return }
        redirectFinished = true
        if opened {
            completeAndExit()
        } else {
            log("redirectToHostApp: host app was not opened; content stays in the App Group")
            hideProgressOverlay()
            hostAppDidNotOpen()
        }
    }

    @available(iOS 18.0, *)
    private func openHostAppWithFallbacks(_ url: URL) {
        // Safety net: some iOS versions never call the completion handler.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, !self.redirectFinished else { return }
            self.log("redirectToHostApp: no answer from the system after 3s")
            self.finishRedirect(opened: false)
        }

        // 1) UIApplication.open(_:options:completionHandler:) found via the responder chain.
        openViaResponderChain(url) { [weak self] handled, success in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.log("redirectToHostApp: responder-chain open handled=\(handled) success=\(success)")
                if handled && success {
                    self.finishRedirect(opened: true)
                    return
                }
                // 2) NSExtensionContext.open(_:), accepted by some extension types.
                self.extensionContext?.open(url, completionHandler: { [weak self] ok in
                    DispatchQueue.main.async {
                        self?.log("redirectToHostApp: extensionContext.open success=\(ok)")
                        self?.finishRedirect(opened: ok)
                    }
                })
            }
        }
    }

    // UIApplication.shared is unavailable to extensions at compile time, but the process still
    // has a UIApplication. Find it, then call the public open(_:options:completionHandler:)
    // through its method implementation so the real completion result is reported.
    // `handled` is false when no UIApplication was reachable.
    private func openViaResponderChain(_ url: URL, completion: @escaping (_ handled: Bool, _ success: Bool) -> Void) {
        guard usesResponderChainOpen else { completion(false, false); return }

        var application: UIApplication?
        var responder: UIResponder? = self
        while let current = responder, application == nil {
            application = current as? UIApplication
            responder = current.next
        }
        if application == nil {
            // Not in the responder chain: ask UIApplication for its shared instance.
            let shared = NSSelectorFromString("sharedApplication")
            if UIApplication.responds(to: shared) {
                application = UIApplication.perform(shared)?.takeUnretainedValue() as? UIApplication
            }
        }
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        guard let app = application,
              let method = class_getInstanceMethod(type(of: app), selector) else {
            completion(false, false)
            return
        }

        typealias OpenFunction = @convention(c) (AnyObject, Selector, NSURL, NSDictionary,
                                                 (@convention(block) (Bool) -> Void)?) -> Void
        let open = unsafeBitCast(method_getImplementation(method), to: OpenFunction.self)
        open(app, selector, url as NSURL, [:] as NSDictionary, { success in
            completion(true, success)
        })
    }

    // MARK: - File / thumbnail / metadata helpers
    func getExtension(from url: URL, type: SharingFileType) -> String {
        let parts = url.lastPathComponent.components(separatedBy: ".")
        var ex: String? = nil
        if parts.count > 1 { ex = parts.last }
        if ex == nil {
            switch type {
            case .image: ex = "png"
            case .video: ex = "mp4"
            case .file: ex = "txt"
            case .contact: ex = "vcf"
            case .text: ex = "txt"
            case .url: ex = "txt"
            }
        }
        return ex ?? "bin"
    }

    // The name comes from the sending app: it is sanitized (no separators, no "." / "..",
    // no control characters) and replaced by a generated name when nothing usable is left.
    func getFileName(from url: URL, type: SharingFileType) -> String {
        if let name = fsiSanitizedFileName(url.lastPathComponent) { return name }
        return UUID().uuidString + "." + getExtension(from: url, type: type)
    }

    func copyFile(at srcURL: URL, to dstURL: URL) -> Bool {
        guard srcURL.isFileURL else {
            log("copyFile error: srcURL is not a file URL: \(srcURL)")
            return false
        }
        guard dstURL.isFileURL else {
            log("copyFile error: dstURL is not a file URL: \(dstURL)")
            return false
        }

        // Files provided by the Files app (iCloud Drive, third-party file
        // providers, etc.) are exposed as security-scoped URLs. Without
        // starting access and coordinating the read, the source file may
        // not be materialized and copyItem silently produces a 0-byte file.
        let needsSecurityScope = srcURL.startAccessingSecurityScopedResource()
        defer {
            if needsSecurityScope { srcURL.stopAccessingSecurityScopedResource() }
        }

        var success = false
        var coordinatorError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: srcURL, options: [], error: &coordinatorError) { coordinatedURL in
            guard FileManager.default.fileExists(atPath: coordinatedURL.path) else {
                log("copyFile error: source file does not exist at coordinated path: \(coordinatedURL.path)")
                return
            }
            do {
                if FileManager.default.fileExists(atPath: dstURL.path) { try FileManager.default.removeItem(at: dstURL) }
                let size = (try? coordinatedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init) ?? 0
                // The copy itself is untouched; a timer only watches how big the copy has grown
                // so the overlay can show a progress bar.
                var reported: Int64 = 0
                var timer: DispatchSourceTimer?
                if size > 0 {
                    copyStarted(total: size)
                    let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                    t.schedule(deadline: .now() + 0.2, repeating: 0.2)
                    t.setEventHandler { [weak self] in
                        let now = (try? FileManager.default.attributesOfItem(atPath: dstURL.path)[.size] as? NSNumber)
                            .flatMap { $0 }?.int64Value ?? 0
                        let capped = min(now, size)
                        if capped > reported {
                            self?.copyAdvanced(by: capped - reported)
                            reported = capped
                        }
                    }
                    t.resume()
                    timer = t
                }
                defer { timer?.cancel() }
                try FileManager.default.copyItem(at: coordinatedURL, to: dstURL)
                if size > reported { copyAdvanced(by: size - reported) }
                success = true
            } catch {
                log("copyFile error copying from \(coordinatedURL.path) to \(dstURL.path): \(error)")
            }
        }
        if let coordinatorError = coordinatorError {
            log("copyFile coordinator error for \(srcURL.path): \(coordinatorError), userInfo: \(coordinatorError.userInfo)")
            return false
        }
        return success
    }

    private func getSharedMediaFile(forVideo: URL) -> SharingFile? {
        let asset = AVAsset(url: forVideo)
        // An unreadable / indefinite video reports a NaN duration, which would trap in Int().
        let seconds = CMTimeGetSeconds(asset.duration)
        let durationMs = seconds.isFinite ? Int((seconds * 1000).rounded()) : 0
        let mime = forVideo.mimeType()

        // The thumbnail lives next to the video, inside its own unique folder.
        let thumbnailPath = forVideo.deletingPathExtension().appendingPathExtension("jpg")

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 360, height: 360)

        // Use first second or zero
        let time = CMTime(seconds: seconds.isFinite ? min(1.0, seconds) : 0, preferredTimescale: 600)
        do {
            let cg = try gen.copyCGImage(at: time, actualTime: nil)
            if let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8) {
                try data.write(to: thumbnailPath)
                return SharingFile(value: forVideo.absoluteString, mimeType: mime, thumbnail: thumbnailPath.absoluteString, duration: durationMs, type: .video)
            }
        } catch {
            log("getSharedMediaFile thumbnail error: \(error)")
        }

        // fallback
        return SharingFile(value: forVideo.absoluteString, mimeType: mime, thumbnail: nil, duration: durationMs, type: .video)
    }

    private func containerURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId)
    }

    // Returns <container>/FSIShares/<uuid>/<name> and creates the folder.
    private func destinationURL(for name: String) -> URL? {
        guard let root = containerURL() else {
            log("destinationURL: App Group container unreachable (appGroupId=\(appGroupId))")
            return nil
        }
        let dir = root
            .appendingPathComponent(shareFolderName, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            log("destinationURL: could not create \(dir.path): \(error)")
            return nil
        }
        // Last line of defence: the copy must land directly inside its own folder, because
        // copyFile removes an existing target before copying.
        let target = dir.appendingPathComponent(fsiSanitizedFileName(name) ?? UUID().uuidString)
        guard fsiIsDirectChild(target, of: dir) else {
            log("destinationURL: refusing a name that leaves its folder: \(name.debugDescription)")
            return nil
        }
        return target
    }

    private func removeStaleShares() {
        guard let root = containerURL()?.appendingPathComponent(shareFolderName, isDirectory: true),
              let entries = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-staleShareAge)
        for entry in entries {
            if let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               modified < cutoff {
                try? FileManager.default.removeItem(at: entry)
            }
        }
    }

    private func completeAndExit() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    // Must run on the main thread. The request is completed only after the user
    // dismisses the alert; completing it right away would tear the alert down.
    private func showErrorAndExit() {
        log("[ERROR] Error loading data!")
        setComposeSheetVisible(true)
        let alert = UIAlertController(title: "Error", message: "Error loading data", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.completeAndExit()
        })
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Logging
    private func log(_ s: String) {
        if debugLogs { print("[FSIShareVC] \(s)") }
        FSILogger.shared.log(s, tag: "ShareVC")
    }
    
}

// MARK: - Extensions
extension URL {
    func mimeType() -> String {
        if #available(iOS 14.0, *) {
            if let ut = UTType(filenameExtension: self.pathExtension), let m = ut.preferredMIMEType { return m }
        } else {
            if let uti = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, self.pathExtension as NSString, nil)?.takeRetainedValue() {
                if let mimetype = UTTypeCopyPreferredTagWithClass(uti, kUTTagClassMIMEType)?.takeRetainedValue() { return mimetype as String }
            }
        }
        return "application/octet-stream"
    }
}

extension NSItemProvider {
    var isContact: Bool { return hasItemConformingToTypeIdentifier(UType.vcard) }
    var isImage: Bool { return hasItemConformingToTypeIdentifier(UType.image) }
    var isMovie: Bool { return hasItemConformingToTypeIdentifier(UType.movie) }
    var isText: Bool {
        hasItemConformingToTypeIdentifier(UType.plainText) || hasItemConformingToTypeIdentifier(UType.text)
    }
    var isURL: Bool { return hasItemConformingToTypeIdentifier(UType.url) }
    var isFile: Bool { return hasItemConformingToTypeIdentifier(UType.fileURL) }
    var isData:Bool { return hasItemConformingToTypeIdentifier(UType.data) }
    var isItem: Bool { hasItemConformingToTypeIdentifier(UType.item) }

    /// The first registered type that is a real document: a PDF, an office file, an archive. It is
    /// data, but not text, a link or an image / movie / contact (those have their own branches).
    /// Generic helper types senders register next to plain text (such as an attributed string)
    /// do not count, so a normal text share stays text. nil when there is none.
    var binaryTypeIdentifier: String? {
        guard #available(iOS 14.0, *) else { return nil }
        for id in registeredTypeIdentifiers where !id.hasPrefix("dyn.") {
            guard let type = UTType(id) else { continue }
            let isDocument = type.conforms(to: .content) || type.conforms(to: .archive)
            if isDocument && type.conforms(to: .data) && !type.conforms(to: .text) && !type.conforms(to: .url)
                && !type.conforms(to: .image) && !type.conforms(to: .movie) && !type.conforms(to: .audiovisualContent)
                && type != .data && type != .item {
                return id
            }
        }
        return nil
    }

}


class SharingFile: Codable {
    var value: String
    var mimeType: String?
    var thumbnail: String?; // video thumbnail
    var duration: Int?; // video duration in milliseconds
    var type: SharingFileType;
    var message: String? // post message
    var title: String? // page title / subject that came with the share
    var target: String? // which Share Extension received it
    var mediaId: String? // never set on iOS (the extension is not given the Photos asset)
    var isViewAction: Bool? // true for a file opened with the app ("Open in"), not shared to it
    
    enum CodingKeys: String, CodingKey {
        case value
        case mimeType
        case thumbnail
        case duration
        case type
        case message
        case title
        case target
        case mediaId
        case isViewAction
    }
    
    init(value: String, mimeType: String? = nil, thumbnail: String?, duration: Int?,
         type: SharingFileType, message: String?=nil, title: String? = nil, target: String? = nil,
         isViewAction: Bool? = nil) {
        self.value = value
        self.mimeType = mimeType
        self.thumbnail = thumbnail
        self.duration = duration
        self.type = type
        self.message = message
        self.title = title
        self.target = target
        self.isViewAction = isViewAction
    }
    
    // Debug method to print out SharedMediaFile details in the console
    func toString() {
        print("[SharingFile] \n\tvalue: \(self.value)\n\tthumbnail: \(self.thumbnail ?? "--" )\n\tduration: \(self.duration ?? 0)\n\ttype: \(self.type)\n\tmimeType: \(String(describing: self.mimeType))\n\tmessage: \(String(describing: self.message))")
    }
}


enum SharingFileType: Int, Codable {
    case text
    case url
    case image
    case video
    case file
    // 5 (web search) and 6 (other) exist only on the Dart side; the numbers are part of the
    // contract with SharedMediaType in lib/model/sharing_file.dart.
    case contact = 7
}

// Unified UTType → works on iOS 11–18
enum UType {
    static var image: String {
        if #available(iOS 14.0, *) {
            return UTType.image.identifier
        } else {
            return kUTTypeImage as String   // old API
        }
    }
    
    static var movie: String {
        if #available(iOS 14.0, *) {
            return UTType.movie.identifier
        } else {
            return kUTTypeMovie as String
        }
    }
    
    
    static var url: String {
        if #available(iOS 14.0, *) {
            return UTType.url.identifier
        } else {
            return kUTTypeURL as String
        }
    }
    
    static var fileURL: String {
        if #available(iOS 14.0, *) {
            return UTType.fileURL.identifier
        } else {
            return kUTTypeFileURL as String
        }
    }
    
    static var text: String {
        if #available(iOS 14.0, *) {
            return UTType.text.identifier
        } else {
            return kUTTypeText as String
        }
    }
    
    static var plainText: String {
        if #available(iOS 14.0, *) {
            return UTType.plainText.identifier
        } else {
            return kUTTypePlainText as String
        }
    }
    
    static var vcard: String {
        if #available(iOS 14.0, *) {
            return UTType.vCard.identifier
        } else {
            return "public.vcard"
        }
    }

    static var data: String {
        if #available(iOS 14.0, *) {
            return UTType.data.identifier
        } else {
            return kUTTypeData as String
        }
    }
    
    static var item: String {
        if #available(iOS 14.0, *) {
            return UTType.item.identifier
        } else {
            return kUTTypeItem as String
        }
    }
}

