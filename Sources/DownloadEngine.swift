import Foundation
import Darwin
import AVFoundation
import CoreVideo
import AudioToolbox

struct DownloadFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

struct DownloadSettings {
    let address: String
    let name: String
    let directory: URL
    let threads: Int
    let hostMode: String
    let cookie: String

    func validated() throws -> DownloadSettings {
        let address = self.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty,
              !address.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw DownloadFailure("Enter a complete HTTP or HTTPS playlist URL.")
        }
        let name = try Self.validateName(self.name)
        try Self.validateDirectory(directory)
        guard (1...64).contains(threads), ["v1", "v2"].contains(hostMode) else {
            throw DownloadFailure("Select a valid connection count and URL mode.")
        }
        guard cookie.rangeOfCharacter(from: .newlines) == nil, !cookie.contains("\0") else {
            throw DownloadFailure("Enter the cookie on one line.")
        }
        return DownloadSettings(address: address, name: name, directory: directory,
                                threads: threads, hostMode: hostMode, cookie: cookie)
    }

    static func validateName(_ raw: String) throws -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".mp4") { name = String(name.dropLast(4)) }
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."),
              name.utf8.count <= 180, name.rangeOfCharacter(from: forbidden) == nil else {
            throw DownloadFailure("Enter a file name without slashes, colons, or a leading dot.")
        }
        return name
    }

    static func validateDirectory(_ directory: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue, FileManager.default.isWritableFile(atPath: directory.path) else {
            throw DownloadFailure("Choose an existing folder you can write to.")
        }
    }
}

enum DownloadEvent {
    case log(String)
    case downloading(Double)
    case remuxing
    case checkingSegments
    case validating
}

// A task owns its process and temporary folder. Cancellation never touches other tasks.
final class DownloadTask {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()
        guard let child = running, child.isRunning else { return }
        child.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
    }

    private func checkCancellation() throws {
        lock.lock()
        let stopped = cancelled
        lock.unlock()
        if stopped { throw DownloadFailure("Download canceled.") }
    }

    func run(settings raw: DownloadSettings, executable: URL, remuxer: URL,
             event: (DownloadEvent) -> Void) throws -> URL {
        let settings = try raw.validated()
        try checkCancellation()
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: executable.path), fm.isExecutableFile(atPath: remuxer.path) else {
            throw DownloadFailure("The bundled download or MP4 tool is missing. Open the complete application bundle.")
        }
        let work = settings.directory.appendingPathComponent(".m3u8-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: work) }

        let child = Process()
        child.executableURL = executable
        child.currentDirectoryURL = work
        // Arguments are passed directly; pasted URLs and cookies never become shell code.
        child.arguments = ["-u", settings.address, "-o", "video", "-sp", work.path,
                           "-n", String(settings.threads), "-ht", settings.hostMode,
                           "-r=false"] + (settings.cookie.isEmpty ? [] : ["-c", settings.cookie])
        let pipe = Pipe()
        child.standardOutput = pipe
        child.standardError = pipe
        child.standardInput = FileHandle.nullDevice
        lock.lock()
        if cancelled { lock.unlock(); throw DownloadFailure("Download canceled.") }
        do {
            try child.run()
            process = child
            lock.unlock()
        } catch {
            lock.unlock()
            throw DownloadFailure("Could not start the downloader: \(error.localizedDescription)")
        }
        defer {
            pipe.fileHandleForReading.closeFile()
            lock.lock(); process = nil; lock.unlock()
        }

        var pending = Data()
        var expectedCount: Int?
        var lastProgress = Date.distantPast
        func consume(_ bytes: Data) {
            let line = String(decoding: bytes, as: UTF8.self)
            if let count = Self.segmentCount(in: line) { expectedCount = count }
            if let progress = Self.progress(in: line) {
                if Date().timeIntervalSince(lastProgress) >= 0.1 || progress >= 1 {
                    lastProgress = Date()
                    event(.downloading(min(progress * 0.9, 0.9)))
                }
            } else if let safe = Self.safeLog(line), !safe.isEmpty {
                event(.log(safe))
            }
        }
        while true {
            let bytes = pipe.fileHandleForReading.availableData
            if bytes.isEmpty { break }
            for byte in bytes {
                if byte == 10 || byte == 13 {
                    if !pending.isEmpty { consume(pending); pending.removeAll(keepingCapacity: true) }
                } else if pending.count < 16384 {
                    pending.append(byte)
                }
            }
        }
        if !pending.isEmpty { consume(pending) }
        child.waitUntilExit()
        try checkCancellation()
        guard child.terminationStatus == 0 else {
            throw DownloadFailure("The downloader exited unexpectedly. Check whether the URL expired or open the activity log for details.")
        }
        event(.checkingSegments)
        let merged = work.appendingPathComponent("video.mp4")
        try Self.validateOutput(in: work.appendingPathComponent("video"),
                                merged: merged, expectedCount: expectedCount,
                                checkCancellation: checkCancellation)
        let prepared = work.appendingPathComponent("prepared.mp4")
        try remux(input: merged, output: prepared, executable: remuxer, event: event)
        return try publish(prepared, directory: settings.directory, name: settings.name)
    }

    func repair(input: URL, directory: URL, name: String, remuxer: URL,
                event: (DownloadEvent) -> Void) throws -> URL {
        let name = try DownloadSettings.validateName(name)
        try DownloadSettings.validateDirectory(directory)
        try checkCancellation()
        let values = try input.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
            throw DownloadFailure("Choose a nonempty video file.")
        }
        let work = directory.appendingPathComponent(".m3u8-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: work) }
        let prepared = work.appendingPathComponent("prepared.mp4")
        try remux(input: input, output: prepared, executable: remuxer, event: event)
        return try publish(prepared, directory: directory, name: name)
    }

    private func remux(input: URL, output: URL, executable: URL, event: (DownloadEvent) -> Void) throws {
        try checkCancellation()
        event(.remuxing)
        let child = Process()
        child.executableURL = executable
        // Stream copy preserves the original video/audio quality; it only changes the container.
        child.arguments = ["-hide_banner", "-loglevel", "error", "-nostdin", "-n", "-xerror",
                           "-fflags", "+genpts", "-i", input.path,
                           "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy",
                           "-movflags", "+faststart", "-f", "mp4", output.path]
        let pipe = Pipe()
        child.standardOutput = pipe
        child.standardError = pipe
        child.standardInput = FileHandle.nullDevice
        lock.lock()
        if cancelled { lock.unlock(); throw DownloadFailure("Task canceled.") }
        do { try child.run(); process = child; lock.unlock() }
        catch { lock.unlock(); throw DownloadFailure("Could not start the MP4 tool: \(error.localizedDescription)") }
        defer {
            pipe.fileHandleForReading.closeFile()
            lock.lock(); process = nil; lock.unlock()
        }
        while true {
            let data = pipe.fileHandleForReading.availableData
            if data.isEmpty { break }
            if let safe = Self.safeLog(String(decoding: data, as: UTF8.self)) { event(.log(safe)) }
        }
        child.waitUntilExit()
        try checkCancellation()
        guard child.terminationStatus == 0 else {
            throw DownloadFailure("Could not create an MP4. The media may be damaged, unsupported, or protected. Open the activity log for details.")
        }
        event(.validating)
        try Self.validateMedia(output)
        try checkCancellation()
        event(.log("Created an MP4 and checked its media tracks with the macOS decoder."))
    }

    private func publish(_ file: URL, directory: URL, name: String) throws -> URL {
        try checkCancellation()
        // Exclusive rename publishes atomically without replacing an existing file.
        // Hold the cancellation lock through publication so cancel and completion have a clear order.
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw DownloadFailure("Download canceled.") }
        for index in 1...10000 {
            let suffix = index == 1 ? "" : " (\(index))"
            let destination = directory.appendingPathComponent(name + suffix + ".mp4")
            if renamex_np(file.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            if errno != EEXIST {
                throw DownloadFailure("Could not save the file: \(String(cString: strerror(errno))). Check free space and folder permissions.")
            }
        }
        throw DownloadFailure("Too many files share this name. Choose another file name.")
    }

    static func validateMedia(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        let header = handle.readData(ofLength: 12)
        handle.closeFile()
        guard header.count == 12, String(decoding: header[4..<8], as: UTF8.self) == "ftyp" else {
            throw DownloadFailure("The output does not have a valid MP4 header.")
        }
        let asset = AVURLAsset(url: file)
        let videos = asset.tracks(withMediaType: .video)
        let duration = CMTimeGetSeconds(asset.duration)
        guard !asset.hasProtectedContent, asset.isPlayable, !videos.isEmpty,
              duration.isFinite, duration > 0 else {
            throw DownloadFailure("macOS could not identify a playable video track.")
        }
        try decodeSample(asset: asset, track: videos[0],
                         settings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        if let audio = asset.tracks(withMediaType: .audio).first {
            try decodeSample(asset: asset, track: audio, settings: [AVFormatIDKey: kAudioFormatLinearPCM])
        }
    }

    private static func decodeSample(asset: AVAsset, track: AVAssetTrack, settings: [String: Any]) throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { throw DownloadFailure("macOS could not decode a track in this video.") }
        reader.add(output)
        guard reader.startReading() else {
            throw DownloadFailure("Playback check failed: \(reader.error?.localizedDescription ?? "Unable to read the video.")")
        }
        defer { reader.cancelReading() }
        guard let sample = output.copyNextSampleBuffer(), CMSampleBufferGetNumSamples(sample) > 0 else {
            throw DownloadFailure("Could not decode a media sample. The file may be damaged or use an unsupported codec.")
        }
    }

    static func segmentCount(in line: String) -> Int? {
        guard let range = line.range(of: "Segments to download:") else { return nil }
        return Int(line[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func progress(in line: String) -> Double? {
        guard line.contains("[Downloading]"),
              let range = line.range(of: #"\d+(?:\.\d+)?%"#, options: .regularExpression),
              let number = Double(line[range].dropLast()), number >= 0, number <= 100 else { return nil }
        return number / 100
    }

    static func safeLog(_ line: String) -> String? {
        let lower = line.lowercased()
        // Upstream reports success even with missing segments; only the wrapper can confirm it.
        if line.contains("[Success]") || line.contains("[Merging]") { return nil }
        // Keep key and cookie diagnostics out of the activity log.
        if lower.contains("key") || lower.contains("cookie") { return nil }
        return line.replacingOccurrences(of: #"https?://[^\s]+"#, with: "[URL hidden]",
                                         options: .regularExpression)
    }

    static func validateOutput(in folder: URL, merged: URL, expectedCount: Int?,
                               checkCancellation: () throws -> Void = {}) throws {
        guard let count = expectedCount, count > 0 else {
            throw DownloadFailure("No video segments found. Enter the URL of a media playlist that lists the video segments.")
        }
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard files.filter({ $0.pathExtension == "ts" }).count == count else {
            throw DownloadFailure("Some segments are missing. Try again with fewer connections or switch URL modes.")
        }
        var total: UInt64 = 0
        for i in 1...count {
            try checkCancellation()
            let segment = folder.appendingPathComponent(String(format: "%05d.ts", i))
            guard let attributes = try? fm.attributesOfItem(atPath: segment.path),
                  let size = attributes[.size] as? NSNumber, size.uint64Value >= 188,
                  let handle = try? FileHandle(forReadingFrom: segment) else {
                throw DownloadFailure("Some segments are missing or empty. Try downloading again.")
            }
            let sample = handle.readData(ofLength: 377)
            handle.closeFile()
            guard sample.first == 0x47, sample.count <= 188 || sample[188] == 0x47,
                  sample.count <= 376 || sample[376] == 0x47 else {
                throw DownloadFailure("The response did not contain valid MPEG-TS segments. The URL may have expired or use an unsupported format.")
            }
            total += size.uint64Value
        }
        let attributes = try fm.attributesOfItem(atPath: merged.path)
        guard let size = attributes[.size] as? NSNumber, size.uint64Value == total, total > 0 else {
            throw DownloadFailure("The merged file failed verification. Check free disk space and try again.")
        }
    }
}
