import SwiftUI
import UniformTypeIdentifiers

struct ApplicationsSettingsView: View {
    @Bindable var preferences: PreferencesManager
    let dockManager: DockManager

    @State private var showingPicker = false
    @State private var showingResetConfirmation = false

    var body: some View {
        Form {
            Section {
                Picker("Dock mode", selection: $preferences.dockMode) {
                    ForEach(DockMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(preferences.dockMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Mode")
            }

            if preferences.dockMode == .mirror {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Read-Only Native Dock Mirror")
                                .font(.body.weight(.medium))
                            Text(nativeStatusSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Refresh Native Dock") {
                            dockManager.refreshNativeDock()
                        }
                    }

                    HStack(spacing: 10) {
                        Button("Switch to Custom Dock") {
                            preferences.dockMode = .custom
                        }
                        Button("Copy Native Apps into Custom Dock") {
                            dockManager.copyNativeDockToCustom()
                        }
                    }
                } header: {
                    Text("Native Dock Sync")
                }

                Section {
                    ForEach(dockManager.mirroredPinnedItems) { item in
                        appRow(item: item, showRemove: false)
                    }
                } header: {
                    Text("Mirrored Applications (\(dockManager.mirroredPinnedItems.count))")
                } footer: {
                    Text("DualDock never modifies your native macOS Dock preferences.")
                }
            } else {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            showingPicker = true
                        } label: {
                            Label("Add Application…", systemImage: "plus")
                        }

                        Spacer()

                        Button("Reset to Defaults") {
                            showingResetConfirmation = true
                        }
                    }
                } header: {
                    Text("Manage Custom Dock")
                } footer: {
                    Text("Drag rows to reorder, or drop .app bundles directly from Finder onto DualDock.")
                }

                Section {
                    if preferences.customItems.isEmpty {
                        ContentUnavailableView(
                            "No Pinned Applications",
                            systemImage: "dock.rectangle",
                            description: Text("Click Add Application… or drag apps from Finder onto DualDock.")
                        )
                    } else {
                        List {
                            ForEach(preferences.customItems) { item in
                                appRow(item: item, showRemove: true)
                            }
                            .onMove { source, destination in
                                dockManager.moveCustomItems(fromOffsets: source, toOffset: destination)
                            }
                        }
                        .frame(minHeight: 210)
                        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                            var handled = false
                            for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                                handled = true
                                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { rawItem, _ in
                                    let url: URL?
                                    if let data = rawItem as? Data {
                                        url = URL(dataRepresentation: data, relativeTo: nil)
                                    } else if let directURL = rawItem as? URL {
                                        url = directURL
                                    } else {
                                        url = nil
                                    }
                                    guard let url, url.pathExtension.lowercased() == "app" else { return }
                                    Task { @MainActor in
                                        _ = dockManager.addCustomApplication(from: url)
                                    }
                                }
                            }
                            return handled
                        }
                    }
                } header: {
                    Text("Custom Dock Applications (\(preferences.customItems.count))")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if preferences.dockMode == .mirror && dockManager.mirroredPinnedItems.isEmpty {
                dockManager.refreshNativeDock()
            }
        }
        .sheet(isPresented: $showingPicker) {
            ApplicationPickerView(dockManager: dockManager)
        }
        .alert("Reset Custom Dock?", isPresented: $showingResetConfirmation) {
            Button("Reset", role: .destructive) {
                dockManager.restoreDefaultCustomConfiguration()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces your Custom Dock list with the default productivity and development applications.")
        }
    }

    private var nativeStatusSummary: String {
        let status = dockManager.nativeDockReadable ? "Source: \(dockManager.nativeDockSource)" : "Native preferences unavailable"
        if let date = dockManager.lastRefreshDate {
            let formatted = date.formatted(date: .omitted, time: .shortened)
            return "\(status) • Updated at \(formatted)"
        }
        return status
    }

    @ViewBuilder
    private func appRow(item: DockItem, showRemove: Bool) -> some View {
        HStack(spacing: 10) {
            if showRemove {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .font(.caption)
            }

            Image(nsImage: dockManager.applicationManager.icon(for: item, targetPointSize: 28, cacheResult: false))
                .resizable()
                .interpolation(.high)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayName)
                Text(item.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if showRemove {
                Button {
                    dockManager.removeCustomItem(item)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove from Custom Dock")
            }
        }
        .padding(.vertical, 2)
    }
}
