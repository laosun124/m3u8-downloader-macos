import Foundation

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--check-media" {
    try DownloadTask.validateMedia(URL(fileURLWithPath: CommandLine.arguments[2]))
    print("PASS: standard MP4 and native video/audio decode")
    exit(0)
}

let executable = URL(fileURLWithPath: CommandLine.arguments[1])
let server = CommandLine.arguments[2]
let remuxer = URL(fileURLWithPath: CommandLine.arguments[3])
let fixture = URL(fileURLWithPath: CommandLine.arguments[4])
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("m3u8-ui-tests-" + UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: root) }
var passed = 0
func check(_ condition: @autoclosure () throws -> Bool, _ label: String) {
    do { guard try condition() else { fatalError("FAIL: " + label) } }
    catch { fatalError("FAIL: " + label + ": " + error.localizedDescription) }
    passed += 1
    print("PASS: " + label)
}
func settings(_ path: String, name: String = "测试视频") -> DownloadSettings {
    DownloadSettings(address: server + path, name: name, directory: root, threads: 4, hostMode: "v1", cookie: "")
}
func fails(_ label: String, _ body: () throws -> Void) {
    do { try body(); fatalError("Expected failure: " + label) }
    catch { passed += 1; print("PASS: " + label + " — " + error.localizedDescription) }
}

check(DownloadTask.segmentCount(in: "Segments to download: 3") == 3, "parse segment count")
check(DownloadTask.progress(in: "[Downloading] ■■  65.20% 00001.ts") == 0.652, "parse progress")
check(DownloadTask.progress(in: "[Merging] 100.00%") == nil, "merging is not download progress")
check(DownloadTask.safeLog("[debug] m3u8Key: SECRET") == nil, "hide decryption key")
check(DownloadTask.safeLog("[Success] Saved to temporary.mp4") == nil, "hide unverified upstream success")
check(DownloadTask.safeLog("error https://example.com/a?token=secret") == "error [URL hidden]", "redact URL tokens")
fails("reject traversal filename") { _ = try settings("/ok/index.m3u8", name: "../bad").validated() }
fails("reject non-http URL") {
    _ = try DownloadSettings(address: "file:///etc/hosts", name: "test", directory: root,
                             threads: 4, hostMode: "v1", cookie: "").validated()
}
fails("reject invalid thread count") {
    _ = try DownloadSettings(address: server, name: "test", directory: root,
                             threads: 0, hostMode: "v1", cookie: "").validated()
}
fails("reject multiline cookie") {
    _ = try DownloadSettings(address: server, name: "test", directory: root,
                             threads: 4, hostMode: "v1", cookie: "a=b\r\nInjected: 1").validated()
}

let original = root.appendingPathComponent("测试视频.mp4")
let sentinel = Data("existing file".utf8)
try sentinel.write(to: original)
var receivedProgress = false
var validated = false
let output = try DownloadTask().run(settings: settings("/ok/index.m3u8"), executable: executable, remuxer: remuxer) { event in
    switch event {
    case .downloading: receivedProgress = true
    case .validating: validated = true
    default: break
    }
}
check(output.lastPathComponent == "测试视频 (2).mp4", "number duplicate filename")
check(try Data(contentsOf: original) == sentinel, "preserve existing file")
check(String(decoding: try Data(contentsOf: output)[4..<8], as: UTF8.self) == "ftyp", "save actual MP4 instead of renamed TS")
try DownloadTask.validateMedia(output)
check(true, "system decoder accepts downloaded MP4")
check(receivedProgress && validated, "emit progress and validation events")
check(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".m3u8-") }.isEmpty, "clean successful task directory")

for path in ["/missing/index.m3u8", "/empty/index.m3u8", "/nested/index.m3u8", "/html/index.m3u8", "/fake/index.m3u8"] {
    fails("do not publish invalid download " + path) {
        _ = try DownloadTask().run(settings: settings(path, name: "invalid"), executable: executable, remuxer: remuxer) { _ in }
    }
    check(!fm.fileExists(atPath: root.appendingPathComponent("invalid.mp4").path), "no invalid final file " + path)
}

let cancel = DownloadTask()
var requestedCancel = false
fails("cancel running process") {
    _ = try cancel.run(settings: settings("/slow/index.m3u8", name: "cancelled"), executable: executable, remuxer: remuxer) { event in
        if case .downloading = event, !requestedCancel { requestedCancel = true; cancel.cancel() }
    }
}
check(requestedCancel, "cancel exercised after process started")
check(!fm.fileExists(atPath: root.appendingPathComponent("cancelled.mp4").path), "cancel leaves no final file")
check(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".m3u8-") }.isEmpty, "clean failed and cancelled directories")
let precancelled = DownloadTask()
precancelled.cancel()
fails("cancel before start") {
    _ = try precancelled.run(settings: settings("/ok/index.m3u8"), executable: executable, remuxer: remuxer) { _ in }
}
let literalName = "影片 $(literal); & 空格"
let literal = try DownloadTask().run(settings: settings("/ok/index.m3u8", name: literalName), executable: executable, remuxer: remuxer) { _ in }
check(literal.lastPathComponent == literalName + ".mp4", "handle shell characters literally")

let old = root.appendingPathComponent("old.mp4")
let oldBytes = try Data(contentsOf: fixture)
try oldBytes.write(to: old)
let repaired = try DownloadTask().repair(input: old, directory: root, name: "repaired", remuxer: remuxer) { _ in }
check(try Data(contentsOf: old) == oldBytes, "repair preserves source file")
try DownloadTask.validateMedia(repaired)
check(true, "repair renamed TS into decodable standard MP4")
let bad = root.appendingPathComponent("bad.mp4")
try sentinel.write(to: bad)
fails("reject invalid media during repair") {
    _ = try DownloadTask().repair(input: bad, directory: root, name: "bad-fixed", remuxer: remuxer) { _ in }
}
check(!fm.fileExists(atPath: root.appendingPathComponent("bad-fixed.mp4").path), "failed repair has no final file")
let stoppedRemux = DownloadTask()
fails("cancel before remux launch") {
    _ = try stoppedRemux.repair(input: old, directory: root, name: "stopped", remuxer: remuxer) { event in
        if case .remuxing = event { stoppedRemux.cancel() }
    }
}
check(!fm.fileExists(atPath: root.appendingPathComponent("stopped.mp4").path), "cancelled remux has no final file")
check(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".m3u8-") }.isEmpty, "clean repair task directories")
print("\n\(passed) checks passed against the bundled downloader.")
