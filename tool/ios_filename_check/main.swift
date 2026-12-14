// Checks the iOS file-name hardening (FSIFileName.swift) against real files on disk. Foundation only:
//   swiftc ios/flutter_sharing_intent/Sources/flutter_sharing_intent/FSIFileName.swift \
//          tool/ios_filename_check/main.swift -o /tmp/fsi_filename_check && /tmp/fsi_filename_check
// Prints ALL PASSED and exits 0 when everything holds.

import Foundation
var failures = 0
func check(_ cond: Bool, _ msg: String) { if !cond { failures += 1; print("FAIL:", msg) } }

// --- the sanitizer
check(fsiSanitizedFileName("holiday photo (1).jpg") == "holiday photo (1).jpg", "ordinary name kept")
check(fsiSanitizedFileName("Filename-With-Umlaut-U\u{0308}.txt") == "Filename-With-Umlaut-U\u{0308}.txt", "unicode kept")
check(fsiSanitizedFileName("日本語 ファイル.png") == "日本語 ファイル.png", "japanese kept")
for bad in [nil, "", "   ", ".", "..", "../..", "a/..", "/", "///", " .. "] as [String?] {
    check(fsiSanitizedFileName(bad) == nil, "rejected: \(String(describing: bad))")
}
check(fsiSanitizedFileName("\n.\n") == "_._", "control characters become underscores, giving a harmless name")
check(fsiSanitizedFileName("../../databases/x.db") == "x.db", "traversal stripped to last component")
check(fsiSanitizedFileName("/etc/passwd") == "passwd", "absolute path stripped")
check(fsiSanitizedFileName("..\\..\\evil.txt") == "evil.txt", "backslashes treated as separators")
let ctl = fsiSanitizedFileName("a\u{0}b\u{1F}c\u{7F}d.txt")!
check(!ctl.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }, "control characters removed")
let long = fsiSanitizedFileName(String(repeating: "あ", count: 300) + ".pdf")!
check(long.utf8.count <= 200 && long.hasSuffix(".pdf"), "long name shortened, extension kept (\(long.utf8.count) bytes)")

// --- the destination guard, end to end against a real folder tree
let fm = FileManager.default
for hostile in ["..", ".", "../..", "a/../..", "..\\x", "x/../../.."] {
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fsi_fix_\(UUID().uuidString)")
    let shares = root.appendingPathComponent("FSIShares", isDirectory: true)
    let dir = shares.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let other = shares.appendingPathComponent("OTHER-SHARE", isDirectory: true)
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try! fm.createDirectory(at: other, withIntermediateDirectories: true)
    fm.createFile(atPath: other.appendingPathComponent("precious.jpg").path, contents: Data("x".utf8))

    let senderName = URL(fileURLWithPath: "/tmp/innocent/" + hostile).lastPathComponent
    let name = fsiSanitizedFileName(senderName) ?? UUID().uuidString + ".bin"   // getFileName()
    let target = dir.appendingPathComponent(fsiSanitizedFileName(name) ?? UUID().uuidString)
    check(fsiIsDirectChild(target, of: dir), "target stays inside its folder for \(hostile)")
    if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }   // copyFile()
    check(fm.fileExists(atPath: other.appendingPathComponent("precious.jpg").path), "other share survives for \(hostile)")
    try? fm.removeItem(at: root)
}
// the guard itself rejects what the sanitizer would never produce
let d = URL(fileURLWithPath: "/tmp/f/uuid", isDirectory: true)
check(!fsiIsDirectChild(d.appendingPathComponent(".."), of: d), "guard rejects ..")
check(!fsiIsDirectChild(d.appendingPathComponent("."), of: d), "guard rejects .")
check(!fsiIsDirectChild(d.appendingPathComponent("a/b"), of: d), "guard rejects nested")
check(fsiIsDirectChild(d.appendingPathComponent("ok.jpg"), of: d), "guard accepts a normal file")

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
