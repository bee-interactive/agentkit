import AppKit
import Observation

@MainActor
public struct FolderGrant {
    let ask: (URL) -> URL?
    let remember: (URL) -> Data?
    let recall: (Data) -> URL?

    public init(ask: @escaping (URL) -> URL?, remember: @escaping (URL) -> Data?, recall: @escaping (Data) -> URL?) {
        self.ask = ask
        self.remember = remember
        self.recall = recall
    }

    public static let standard = FolderGrant(
        ask: { folder in
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.directoryURL = folder
            panel.prompt = String(localized: "Autoriser")
            return panel.runModal() == .OK ? panel.url : nil
        },
        remember: { url in
            try? url.bookmarkData(options: .withSecurityScope)
        },
        recall: { data in
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &isStale), !isStale else {
                return nil
            }
            return url
        }
    )
}

@MainActor
@Observable
public final class ClaudeLink {
    public enum State: Hashable, Sendable {
        case absent
        case disconnected
        case connected
        case restarting
        case failed(String)

        public var label: String? {
            switch self {
            case .absent, .disconnected: nil
            case .connected: "Connecté"
            case .restarting: "Relancer Claude"
            case let .failed(reason): reason
            }
        }
    }

    static let bookmarkKey = "claudeFolder"
    static let fileName = "claude_desktop_config.json"
    public static let standardFolder: URL = {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appending(path: "Library/Application Support/Claude", directoryHint: .isDirectory)
    }()

    @ObservationIgnored let app: AgentApp
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let folder: URL
    @ObservationIgnored let command: String
    @ObservationIgnored let grant: FolderGrant
    public private(set) var state = State.absent

    public init(
        app: AgentApp,
        defaults: UserDefaults = .standard,
        folder: URL = ClaudeLink.standardFolder,
        command: String = Bundle.main.executablePath ?? "",
        grant: FolderGrant = .standard
    ) {
        self.app = app
        self.defaults = defaults
        self.folder = folder
        self.command = command
        self.grant = grant
        refresh()
    }

    public var isLinked: Bool {
        state == .connected || state == .restarting
    }

    public func refresh() {
        guard FileManager.default.fileExists(atPath: folder.path) else {
            state = .absent
            return
        }
        guard state != .restarting else {
            return
        }
        state = .disconnected
        if let known = rememberedFolder() {
            access(known) { file in
                let servers = try Self.settings(in: file)["mcpServers"] as? [String: Any]
                let server = servers?[app.name] as? [String: Any]
                state = server?["command"] as? String == command ? .connected : .disconnected
            }
        }
    }

    public func toggle() {
        guard let authorized = rememberedFolder() ?? askForFolder() else {
            return
        }
        let connects = !isLinked
        access(authorized) { file in
            var settings = try Self.settings(in: file)
            var servers = settings["mcpServers"] as? [String: Any] ?? [:]
            servers[app.name] = connects ? ["command": command, "args": ["mcp"]] : nil
            settings["mcpServers"] = servers
            let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: file, options: .atomic)
            state = connects ? .restarting : .disconnected
        }
    }

    func askForFolder() -> URL? {
        guard let chosen = grant.ask(folder) else {
            return nil
        }
        guard chosen.standardizedFileURL.path == folder.standardizedFileURL.path else {
            state = .failed("Mauvais dossier")
            return nil
        }
        defaults.set(grant.remember(chosen), forKey: Self.bookmarkKey)
        return chosen
    }

    func rememberedFolder() -> URL? {
        defaults.data(forKey: Self.bookmarkKey).flatMap(grant.recall)
    }

    func access(_ folder: URL, _ body: (URL) throws -> Void) {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                folder.stopAccessingSecurityScopedResource()
            }
        }
        do {
            try body(folder.appending(path: Self.fileName))
        } catch {
            state = .failed("Réglages de Claude illisibles")
        }
    }

    static func settings(in file: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return [:]
        }
        let data = try Data(contentsOf: file)
        guard !data.isEmpty else {
            return [:]
        }
        guard let settings = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return settings
    }
}
