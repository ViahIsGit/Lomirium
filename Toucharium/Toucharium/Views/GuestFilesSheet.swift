// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import TouchariumCore
import UniformTypeIdentifiers

/// Real host-guest Files bridge communicating over `AF_VSOCK` port 5600 with
/// `toucharium-agent` to browse `/home/phablet`, import files from iOS Files into
/// Ubuntu Touch, and export Ubuntu Touch files to iOS Files.
struct GuestFilesSheet: View {
    @Bindable var controller: TouchariumRuntimeController
    @Environment(\.dismiss) private var dismiss

    @State private var currentPath = "/home/phablet"
    @State private var entries: [GuestFileEntry] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showImportPicker = false
    @State private var exportedFileURL: URL?

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(TouchariumTheme.statusRed)
                    }
                }

                if let exportedFileURL {
                    Section("Ready to Save to iOS Files") {
                        ShareLink(item: exportedFileURL) {
                            Label("Share / Save \(exportedFileURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section(currentPath) {
                    if currentPath != "/home/phablet" {
                        Button {
                            let parent = (currentPath as NSString).deletingLastPathComponent
                            currentPath = parent.hasPrefix("/home/phablet") ? parent : "/home/phablet"
                            Task { await loadDirectory() }
                        } label: {
                            Label("..", systemImage: "arrow.up.left")
                        }
                    }

                    if isLoading {
                        ProgressView("Reading Ubuntu Touch files...")
                    } else if entries.isEmpty {
                        Text("Directory is empty or toucharium-agent is not yet ready.")
                            .font(.caption)
                            .foregroundStyle(TouchariumTheme.textSecondary)
                    } else {
                        ForEach(entries) { entry in
                            HStack {
                                Image(systemName: entry.isDir ? "folder.fill" : "doc.fill")
                                    .foregroundStyle(entry.isDir ? TouchariumTheme.accentOrange : TouchariumTheme.accentPurple)
                                VStack(alignment: .leading) {
                                    Text(entry.name)
                                        .font(.subheadline)
                                    if !entry.isDir {
                                        Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(TouchariumTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                if entry.isDir {
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(TouchariumTheme.textTertiary)
                                } else {
                                    Button("Export") {
                                        Task { await exportEntry(entry) }
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if entry.isDir {
                                    currentPath = entry.path
                                    Task { await loadDirectory() }
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TouchariumTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Ubuntu Touch Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showImportPicker = true
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await loadDirectory()
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await importHostFile(url) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func loadDirectory() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            entries = try await controller.guestBridge.listFiles(path: currentPath)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importHostFile(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let destPath = (currentPath as NSString).appendingPathComponent(url.lastPathComponent)
            _ = try await controller.guestBridge.writeFile(path: destPath, data: data)
            await loadDirectory()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportEntry(_ entry: GuestFileEntry) async {
        do {
            let data = try await controller.guestBridge.readFile(path: entry.path)
            let tempOut = FileManager.default.temporaryDirectory.appendingPathComponent(entry.name)
            try data.write(to: tempOut, options: .atomic)
            exportedFileURL = tempOut
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
