import SwiftUI
import AppKit

private let accent = Color(red: 0.08, green: 0.39, blue: 0.78)

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    inputs
                    advanced
                    status
                    logSection
                }
                .padding(28)
            }
            Divider()
            HStack {
                if let output = model.output {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                    Button("Open File") { NSWorkspace.shared.open(output) }
                } else {
                    Button("Repair Existing File…") { model.repairExisting() }
                        .disabled(model.busy)
                        .help("Repackage a TS or MP4 as a standard MP4 and keep the original.")
                }
                Spacer()
                if model.busy {
                    Button(model.cancelling ? "Canceling…" : "Cancel") { model.cancel() }
                        .disabled(model.cancelling)
                } else {
                    Button(action: model.start) {
                        Label("Start Download", systemImage: "arrow.down.to.line")
                            .padding(.horizontal, 8).padding(.vertical, 3)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 18)
        }
        .frame(minWidth: 600, minHeight: 660)
        .background(Color(NSColor.windowBackgroundColor))
        .accentColor(accent)
    }

    private var header: some View {
        HStack(spacing: 15) {
            Image(systemName: "arrow.down.to.line.alt")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: 56, height: 56)
                .background(accent.opacity(0.09)).cornerRadius(14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("M3U8 Downloader").font(.system(size: 25, weight: .semibold))
                Text("Save an M3U8 stream as an MP4 file.")
                    .font(.system(size: 13)).foregroundColor(.secondary)
            }
            Spacer()
        }
    }

    private var inputs: some View {
        VStack(alignment: .leading, spacing: 19) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Playlist URL").font(.system(size: 13, weight: .medium))
                HStack(spacing: 8) {
                    TextField("https://example.com/video/index.m3u8", text: $model.address)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .accessibilityLabel("Playlist URL")
                    Button("Paste") { model.paste() }
                }
                Text("Enter the direct URL of an M3U8 playlist.")
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("File Name").font(.system(size: 13, weight: .medium))
                HStack {
                    TextField("My Video", text: $model.filename)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .accessibilityLabel("File Name")
                    Text(".mp4").foregroundColor(.secondary).font(.system(size: 13))
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Save To").font(.system(size: 13, weight: .medium))
                HStack(spacing: 8) {
                    Image(systemName: "folder").foregroundColor(.secondary)
                    Text(model.directory.path)
                        .font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        .help(model.directory.path)
                    Spacer(minLength: 0)
                    Button("Choose…") { model.chooseDirectory() }
                }
            }
        }
        .padding(20)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.07), lineWidth: 1))
        .disabled(model.busy)
    }

    private var advanced: some View {
        DisclosureGroup(isExpanded: $model.showAdvanced) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Connections").frame(width: 88, alignment: .leading)
                    Picker("Connections", selection: $model.threads) {
                        ForEach([4, 8, 16, 24, 32], id: \.self) { n in Text("\(n)").tag(n) }
                    }.labelsHidden().frame(width: 115)
                    Text("Use fewer connections if downloads stall.").font(.system(size: 11)).foregroundColor(.secondary)
                }
                HStack {
                    Text("URL Mode").frame(width: 88, alignment: .leading)
                    Picker("URL Mode", selection: $model.hostMode) {
                        Text("Default (v1)").tag("v1")
                        Text("Compatibility (v2)").tag("v2")
                    }.labelsHidden().frame(width: 185)
                }
                HStack {
                    Text("Cookie").frame(width: 88, alignment: .leading)
                    SecureField("Optional", text: $model.cookie)
                        .textFieldStyle(RoundedBorderTextFieldStyle()).accessibilityLabel("Cookie")
                }
                Text("Try Compatibility mode if segment links fail. Cookies are kept in memory.")
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            .font(.system(size: 12)).padding(.top, 14).padding(.leading, 18)
            .disabled(model.busy)
        } label: {
            Text("Advanced Settings").font(.system(size: 13, weight: .medium))
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: model.failed ? "exclamationmark.circle" : (model.output == nil ? "arrow.down.circle" : "checkmark.circle.fill"))
                    .foregroundColor(model.failed ? .red : (model.output == nil ? accent : .green))
                Text(model.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if model.busy || model.output != nil {
                    Text("\(Int(model.progress * 100))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.secondary)
                }
            }
            if model.busy && model.progress == 0 {
                ProgressView().progressViewStyle(LinearProgressViewStyle())
            } else {
                ProgressView(value: model.progress).progressViewStyle(LinearProgressViewStyle())
            }
            Text(model.message).font(.system(size: 12)).foregroundColor(model.failed ? .red : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var logSection: some View {
        DisclosureGroup(isExpanded: $model.showLogs) {
            ScrollView {
                Text(model.logs.isEmpty ? "Activity will appear here when a task starts." : model.logs)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .frame(height: 145)
            .background(Color(NSColor.textBackgroundColor)).cornerRadius(6)
            .padding(.top, 10)
        } label: {
            Text("Activity Log").font(.system(size: 12)).foregroundColor(.secondary)
        }
    }
}
