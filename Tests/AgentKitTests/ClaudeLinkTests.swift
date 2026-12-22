import AppKit
import Testing
@testable import AgentKit

@MainActor
final class ClaudeFolder {
    let folder = FileManager.default.temporaryDirectory.appending(path: "claude-\(UUID().uuidString)", directoryHint: .isDirectory)
    let defaults = UserDefaults(suiteName: "agent.claude.\(UUID().uuidString)")!
    var chosen: URL?
    var requests = 0

    init(contents: String? = nil) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        chosen = folder
        if let contents {
            try contents.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    var file: URL {
        folder.appending(path: ClaudeLink.fileName)
    }

    var grant: FolderGrant {
        FolderGrant(
            ask: { [unowned self] _ in
                requests += 1
                return chosen
            },
            remember: { Data($0.path.utf8) },
            recall: { URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)) }
        )
    }

    func link(command: String = "/Applications/Essai.app/Contents/MacOS/Essai") -> ClaudeLink {
        ClaudeLink(app: SampleTool.app, defaults: defaults, folder: folder, command: command, grant: grant)
    }

    func settings() throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

@MainActor
struct ClaudeLinkTests {
    @Test func connectingKeepsTheOtherSettings() throws {
        let claude = try ClaudeFolder(contents: #"{"preferences":{"zoom":1.5,"path":"/a/b"},"mcpServers":{"autre":{"command":"x"}}}"#)
        defer { claude.remove() }
        let link = claude.link()
        #expect(link.state == .disconnected)
        link.toggle()
        #expect(link.state == .restarting)
        #expect(link.isLinked)
        #expect(try claude.settings() == [
            "preferences": ["zoom": 1.5, "path": "/a/b"],
            "mcpServers": ["autre": ["command": "x"], "essai": ["command": "/Applications/Essai.app/Contents/MacOS/Essai", "args": ["mcp"]]],
        ])
        link.refresh()
        #expect(link.state == .restarting)
        #expect(claude.link().state == .connected)
        link.toggle()
        #expect(link.state == .disconnected)
        #expect(!link.isLinked)
        #expect(try claude.settings() == ["preferences": ["zoom": 1.5, "path": "/a/b"], "mcpServers": ["autre": ["command": "x"]]])
        #expect(claude.requests == 1)
    }

    @Test(arguments: [nil, ""])
    func connectingWorksWithoutExistingSettings(contents: String?) throws {
        let claude = try ClaudeFolder(contents: contents)
        defer { claude.remove() }
        claude.link().toggle()
        #expect(try claude.settings() == ["mcpServers": ["essai": ["command": "/Applications/Essai.app/Contents/MacOS/Essai", "args": ["mcp"]]]])
    }

    @Test func anotherCopyOfTheAppIsNotConnected() throws {
        let claude = try ClaudeFolder()
        defer { claude.remove() }
        claude.link(command: "/ailleurs/Essai").toggle()
        let link = claude.link()
        #expect(link.state == .disconnected)
        link.toggle()
        #expect(claude.link().state == .connected)
    }

    @Test(arguments: ["{oups", "[1]"])
    func unreadableSettingsAreLeftAlone(contents: String) throws {
        let claude = try ClaudeFolder(contents: contents)
        defer { claude.remove() }
        let link = claude.link()
        link.toggle()
        #expect(link.state == .failed("Réglages de Claude illisibles"))
        #expect(try String(contentsOf: claude.file, encoding: .utf8) == contents)
        #expect(claude.link().state == .failed("Réglages de Claude illisibles"))
    }

    @Test func theRightFolderIsRequired() throws {
        let claude = try ClaudeFolder()
        defer { claude.remove() }
        let link = claude.link()
        claude.chosen = nil
        link.toggle()
        #expect(link.state == .disconnected)
        claude.chosen = FileManager.default.temporaryDirectory
        link.toggle()
        #expect(link.state == .failed("Mauvais dossier"))
        #expect(!FileManager.default.fileExists(atPath: claude.file.path))
    }

    @Test func withoutClaudeThereIsNothingToConnect() {
        let link = ClaudeLink(app: SampleTool.app, folder: URL(fileURLWithPath: "/nulle/part"))
        #expect(link.state == .absent)
        #expect(ClaudeLink.standardFolder.path.hasSuffix("/Library/Application Support/Claude"))
        #expect(!ClaudeLink.standardFolder.path.contains("Containers"))
    }

    @Test func bookmarksLeadBackToTheFolder() throws {
        let claude = try ClaudeFolder()
        defer { claude.remove() }
        let grant = FolderGrant.standard
        let bookmark = try #require(grant.remember(claude.folder))
        #expect(grant.recall(bookmark)?.resolvingSymlinksInPath().path == claude.folder.resolvingSymlinksInPath().path)
        #expect(grant.recall(Data([1, 2, 3])) == nil)
    }

    @Test func statusesAreShort() {
        #expect(ClaudeLink.State.absent.label == nil)
        #expect(ClaudeLink.State.disconnected.label == nil)
        #expect(ClaudeLink.State.connected.label == "Connecté")
        #expect(ClaudeLink.State.restarting.label == "Relancer Claude")
        #expect(ClaudeLink.State.failed("Non").label == "Non")
    }

    @Test func commandsNameTheApp() {
        let path = "/Applications/Essai.app/Contents/MacOS/Essai"
        #expect(AgentCommand.claudeCode.line(for: SampleTool.app, executable: path) == "claude mcp add --scope user essai -- \(path) mcp")
        #expect(AgentCommand.codex.line(for: SampleTool.app, executable: "/Mes apps/Essai") == "codex mcp add essai -- \"/Mes apps/Essai\" mcp")
        #expect(AgentCommand.allCases.map(\.title) == ["Claude Code", "Codex"])
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("agent.\(UUID().uuidString)"))
        AgentCommand.codex.copy(for: SampleTool.app, executable: path, to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "codex mcp add essai -- \(path) mcp")
    }
}
