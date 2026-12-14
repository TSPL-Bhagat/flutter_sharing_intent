// FSIFileName.swift
// The name of a shared file comes from the sending app, so it is never trusted as a path.
// Foundation only, so it can be tested without UIKit.

import Foundation

/// Reduces a sender-supplied name to a plain, safe file name, or returns nil when nothing
/// usable is left (the caller then generates its own name).
///
/// Without this, a URL ending in `..` would make the copy target `<share folder>/..`, and the
/// extension deletes an existing target before copying: that removes the whole share folder.
func fsiSanitizedFileName(_ raw: String?) -> String? {
    guard let raw = raw else { return nil }
    // Keep only the last path component, whichever separator the sender used.
    var name = raw.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
    // Control characters (including NUL) can truncate or hide parts of a name.
    name = String(name.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7F ? "_" : Character($0) })
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty || name == "." || name == ".." { return nil }
    // Very long names fail on disk (255 bytes); keep the tail so the extension survives.
    while name.utf8.count > 200 { name.removeFirst() }
    return name
}

/// True when `target` is directly inside `folder` (after resolving any `.` / `..`).
func fsiIsDirectChild(_ target: URL, of folder: URL) -> Bool {
    let parent = target.deletingLastPathComponent().standardizedFileURL.path
    let expected = folder.standardizedFileURL.path
    return parent == expected && target.standardizedFileURL.path != expected
}

/// A share's title (page title / subject) trimmed, or nil when it is empty.
func fsiCleanTitle(_ raw: String?) -> String? {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed?.isEmpty == false) ? trimmed : nil
}
