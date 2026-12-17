import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ApplicationPickerView: View {
    let dockManager: DockManager
    @Environment(\.dismiss) private var dismiss

    @State private var installedApps: [DockItem] = []
    @State private var isLoading = true
    @State private var searchText = ""

    private var filteredApps: [DockItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return installedApps }
        return installedApps.filter {
            $0.displayName.localizedCaseInsensitiveContains(query)
                || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var existingKeys: Set<String> {
        Set(dockManager.preferences.customItems.map(\.canonicalKey))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Add Application")
                    .font(.headline)
                Spacer()
                Button("Browse…") {
                    browseForApplication()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search installed applications", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider()

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning installed applications…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                ContentUnavailableView(
                    "No Matching Applications",
                    systemImage: "app.dashed",
                    description: Text("Try a different search term or click Browse… to select an application bundle.")
                )
            } else {
                List(filteredApps) { app in
                    let alreadyAdded = existingKeys.contains(app.canonicalKey)
                    HStack(spacing: 12) {
                        Image(nsImage: dockManager.applicationManager.icon(for: app, targetPointSize: 32, cacheResult: false))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 28, height: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.displayName)
                                .font(.body)
                            Text(app.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        if alreadyAdded {
                            Label("Added", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Add") {
                                _ = dockManager.addCustomItem(app)
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                Text("\(dockManager.preferences.customItems.count) pinned in Custom Dock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 520, height: 440)
        .task {
            let apps = await ApplicationManager.discoverInstalledApplications()
            installedApps = apps
            isLoading = false
        }
    }

    private func browseForApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose Application"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        if panel.runModal() == .OK {
            for url in panel.urls {
                _ = dockManager.addCustomApplication(from: url)
            }
        }
    }
}
