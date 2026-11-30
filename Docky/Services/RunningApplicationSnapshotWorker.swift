import AppKit
import Foundation

nonisolated struct RunningApp: Hashable, Identifiable, Sendable {
    let bundleIdentifier: String
    let localizedName: String
    let processIdentifier: pid_t
    let bundleURL: URL?
    let launchDate: Date?
    let isHidden: Bool

    var id: String { bundleIdentifier }
}


/// Launch Services can synchronously wait on another process. Keep those reads
/// off MainActor; only immutable app values return to the UI. AppKit documents
/// NSWorkspace.runningApplications and NSRunningApplication as thread safe.
actor RunningApplicationSnapshotWorker {
    typealias Loader = @Sendable (String?) -> [String: RunningApp]
    private let load: Loader

    init(load: @escaping Loader = RunningApplicationSnapshotWorker.readSnapshot) {
        self.load = load
    }

    func snapshot(excluding bundleIdentifier: String?) -> [String: RunningApp] {
        load(bundleIdentifier)
    }

    nonisolated private static func readSnapshot(excluding dockyBundleID: String?) -> [String: RunningApp] {
        let regular = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != dockyBundleID
        }
        var newMap: [String: RunningApp] = [:]
        for app in regular {
            guard let bundleID = app.bundleIdentifier else { continue }
            newMap[bundleID] = RunningApp(
                bundleIdentifier: bundleID,
                localizedName: app.localizedName ?? bundleID,
                processIdentifier: app.processIdentifier,
                bundleURL: app.bundleURL,
                launchDate: app.launchDate,
                isHidden: app.isHidden
            )
        }

        return newMap
    }
}
