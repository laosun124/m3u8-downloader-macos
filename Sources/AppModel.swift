import AppKit
import SwiftUI

final class AppModel: ObservableObject {
    @Published var address = ""
    @Published var filename = "My Video"
    @Published var directory: URL
    @Published var threads: Int
    @Published var hostMode: String
    @Published var cookie = ""
    @Published var busy = false
    @Published var cancelling = false
    @Published var progress: Double = 0
    @Published var title = "Ready to Download"
    @Published var message = "Paste a playlist URL to get started."
    @Published var failed = false
    @Published var output: URL?
    @Published var logs = ""
    @Published var showAdvanced = false
    @Published var showLogs = false
    private var task: DownloadTask?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        directory = defaults.string(forKey: "saveDirectory").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let savedThreads = defaults.integer(forKey: "threads")
        threads = [4, 8, 16, 24, 32].contains(savedThreads) ? savedThreads : 24
        hostMode = defaults.string(forKey: "hostMode") == "v2" ? "v2" : "v1"
    }

    func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Save Folder"
        panel.prompt = "Select Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        if panel.runModal() == .OK, let url = panel.url {
            directory = url
            defaults.set(url.path, forKey: "saveDirectory")
        }
    }

    func paste() {
        if let text = NSPasteboard.general.string(forType: .string) { address = text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func start() {
        guard !busy else { return }
        let raw = DownloadSettings(address: address, name: filename, directory: directory,
                                   threads: threads, hostMode: hostMode, cookie: cookie)
        let settings: DownloadSettings
        do { settings = try raw.validated() }
        catch {
            failed = true; output = nil; title = "Check Your Input"; message = error.localizedDescription
            return
        }
        guard let executable = Bundle.main.url(forResource: "m3u8-darwin-arm64", withExtension: nil),
              let remuxer = Bundle.main.url(forResource: "ffmpeg", withExtension: nil, subdirectory: "FFmpeg") else {
            failed = true; title = "Missing Download Tools"; message = "Open the complete application bundle or rebuild it with build.sh."
            return
        }
        defaults.set(directory.path, forKey: "saveDirectory")
        defaults.set(threads, forKey: "threads")
        defaults.set(hostMode, forKey: "hostMode")
        launch(title: "Loading Playlist", message: "Connecting to the server…") { task, event in
            try task.run(settings: settings, executable: executable, remuxer: remuxer, event: event)
        }
    }

    func repairExisting() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose a Video to Repair"
        panel.prompt = "Repair as MP4"
        panel.allowedFileTypes = ["mp4", "ts", "m2ts", "mov"]
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        guard panel.runModal() == .OK, let input = panel.url else { return }
        guard let remuxer = Bundle.main.url(forResource: "ffmpeg", withExtension: nil, subdirectory: "FFmpeg") else {
            failed = true; title = "Missing MP4 Tool"; message = "Open the complete application bundle."; return
        }
        let directory = self.directory
        let name = input.deletingPathExtension().lastPathComponent + " - Repaired"
        launch(title: "Repairing Video", message: "Creating a standard MP4 and keeping the original.") { task, event in
            try task.repair(input: input, directory: directory, name: name, remuxer: remuxer, event: event)
        }
    }

    private func launch(title: String, message: String,
                        operation: @escaping (DownloadTask, (DownloadEvent) -> Void) throws -> URL) {
        busy = true; cancelling = false; failed = false; output = nil; progress = 0; logs = ""
        self.title = title
        self.message = message
        let task = DownloadTask()
        self.task = task
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<URL, Error>
            do {
                let url = try operation(task) { event in
                    DispatchQueue.main.async { self.receive(event) }
                }
                result = .success(url)
            } catch { result = .failure(error) }
            DispatchQueue.main.async {
                let wasCancelling = self.cancelling
                self.busy = false; self.cancelling = false; self.task = nil
                switch result {
                case .success(let url):
                    self.output = url; self.progress = 1
                    self.title = "File Saved"
                    self.message = url.lastPathComponent
                    self.appendLog("Saved MP4: " + url.lastPathComponent)
                case .failure(let error):
                    self.failed = !wasCancelling
                    self.title = wasCancelling ? "Canceled" : "Task Failed"
                    self.message = wasCancelling ? "Temporary files have been removed." : error.localizedDescription
                    self.appendLog(self.message)
                }
            }
        }
    }

    private func receive(_ event: DownloadEvent) {
        switch event {
        case .log(let line): appendLog(line)
        case .downloading(let value):
            if !cancelling {
                progress = max(progress, value)
                title = "Downloading Video"
                message = "Downloading video segments."
            }
        case .validating:
            if !cancelling { title = "Checking Playback"; message = "Checking video and audio with the macOS decoder."; progress = 0.98 }
        case .checkingSegments:
            if !cancelling { title = "Checking Segments"; message = "Verifying the downloaded segments and the merged file."; progress = 0.90 }
        case .remuxing:
            if !cancelling { title = "Creating MP4"; message = "Copying the original video and audio into an MP4."; progress = 0.93 }
        }
    }

    private func appendLog(_ line: String) {
        logs += (logs.isEmpty ? "" : "\n") + line
        if logs.count > 16000 { logs = String(logs.suffix(12000)) }
    }

    func cancel() {
        guard busy, !cancelling else { return }
        cancelling = true; title = "Canceling"; message = "Stopping the task and cleaning up…"
        task?.cancel()
    }
}
