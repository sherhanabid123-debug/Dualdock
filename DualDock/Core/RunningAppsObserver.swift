import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class RunningAppsObserver {
    private(set) var runningRegularApps: [NSRunningApplication] = []
    private(set) var frontmostBundleIdentifier: String?

    private var runningByBundleID: [String: NSRunningApplication] = [:]
    private var runningByPath: [String: NSRunningApplication] = [:]

    var onRunningAppsChanged: (@MainActor () -> Void)?

    private var observerTokens: [NSObjectProtocol] = []
    private(set) var isObserving: Bool = false

    init() {
        refresh()
        startObserving()
    }

    func stopObserving(clearState: Bool = true) {
        let nc = NSWorkspace.shared.notificationCenter
        for token in observerTokens {
            nc.removeObserver(token)
        }
        observerTokens.removeAll()
        isObserving = false
        if clearState {
            runningRegularApps = []
            runningByBundleID = [:]
            runningByPath = [:]
            frontmostBundleIdentifier = nil
        }
    }

    func refresh() {
        let selfBundleID = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated else { return false }
            guard app.activationPolicy == .regular else { return false }
            if let selfBundleID, app.bundleIdentifier == selfBundleID {
                return false
            }
            return true
        }

        var byBundle: [String: NSRunningApplication] = [:]
        var byPath: [String: NSRunningApplication] = [:]
        for app in apps {
            if let bid = app.bundleIdentifier?.lowercased(), byBundle[bid] == nil {
                byBundle[bid] = app
            }
            if let path = app.bundleURL?.standardizedFileURL.path.lowercased(), byPath[path] == nil {
                byPath[path] = app
            }
        }

        runningRegularApps = apps
        runningByBundleID = byBundle
        runningByPath = byPath
        frontmostBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    func runningApplication(for item: DockItem) -> NSRunningApplication? {
        if let bundleID = item.bundleIdentifier?.lowercased(),
           let match = runningByBundleID[bundleID] {
            return match
        }
        let targetPath = item.path.lowercased()
        return runningByPath[targetPath]
    }

    func isRunning(_ item: DockItem) -> Bool {
        runningApplication(for: item) != nil
    }

    func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        refresh()

        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]

        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refresh()
                    self.onRunningAppsChanged?()
                }
            }
            observerTokens.append(token)
        }
    }
}
