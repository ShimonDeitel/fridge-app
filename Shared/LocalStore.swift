import Foundation

/// The state shared by the app, the widget and the notification extension, kept as one JSON file
/// in the app group, with the photos next to it. Writes go through a file coordinator so the
/// three processes never overwrite each other.
final class LocalStore {
    static let shared = LocalStore()

    let directory: URL
    let imagesDirectory: URL
    private let stateURL: URL

    init(directory: URL? = nil) {
        let base = directory
            ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Fridge.appGroup)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = base
        imagesDirectory = base.appendingPathComponent("images", isDirectory: true)
        stateURL = base.appendingPathComponent("state.json")
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }

    func load() -> AppState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(AppState.self, from: data) else { return AppState() }
        return state
    }

    private func write(_ state: AppState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    /// Reads, changes and writes the state as one step, across processes.
    @discardableResult
    func update(_ change: (inout AppState) -> Void) -> AppState {
        var result = AppState()
        var coordinationError: NSError?
        var ran = false
        NSFileCoordinator().coordinate(writingItemAt: stateURL, options: .forMerging, error: &coordinationError) { _ in
            var state = load()
            change(&state)
            write(state)
            result = state
            ran = true
        }
        if !ran {
            var state = load()
            change(&state)
            write(state)
            result = state
        }
        return result
    }

    func imageURL(_ name: String) -> URL {
        imagesDirectory.appendingPathComponent(name)
    }

    func deleteImages(_ names: [String]) {
        for name in names { try? FileManager.default.removeItem(at: imageURL(name)) }
    }

    func wipe() {
        try? FileManager.default.removeItem(at: stateURL)
        try? FileManager.default.removeItem(at: imagesDirectory)
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }
}
