import Darwin
import Foundation
import Synchronization
import Testing
@testable import AgentKit

struct AgentSocketTests {
    let socket = AgentSocket(path: "/tmp/agent-\(UUID().uuidString.prefix(8)).sock")

    func client(launchTimeout: Duration = .milliseconds(100), launch: @escaping @Sendable () -> Void = {}) -> AgentClient {
        AgentClient(app: SampleTool.app, socket: socket, launchTimeout: launchTimeout, replyTimeout: 1, launch: launch)
    }

    @Test func callsGoThroughAndComeBack() throws {
        defer { unlink(socket.path) }
        try AgentListener(socket: socket) { .done([.string($0.tool), $0.arguments]) }.start()
        #expect(client().send(AgentCall(tool: "a", arguments: ["x": "é\n"])) == .done(["a", ["x": "é\n"]]))
        let long = JSONValue.string(String(repeating: "abc", count: 100_000))
        #expect(client().send(AgentCall(tool: "b", arguments: long)) == .done(["b", long]))
        let mode = try FileManager.default.attributesOfItem(atPath: socket.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func refusalsComeBack() throws {
        defer { unlink(socket.path) }
        try AgentListener(socket: socket) { _ in .refused("Non") }.start()
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .refused("Non"))
    }

    @Test func theAppIsOpenedWhenNeeded() {
        defer { unlink(socket.path) }
        let socket = socket
        let launches = Mutex(0)
        let reply = client(launchTimeout: .seconds(5)) {
            launches.withLock { $0 += 1 }
            try? AgentListener(socket: socket) { _ in .done(true) }.start()
        }.send(AgentCall(tool: "a", arguments: .null))
        #expect(reply == .done(true))
        #expect(launches.withLock { $0 } == 1)
    }

    @Test func anAppThatNeverOpensIsReported() {
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .refused("Essai ne s’est pas ouvert."))
    }

    @Test func anAppThatNeverAnswersIsReported() throws {
        defer { unlink(socket.path) }
        try AgentListener(socket: socket) { _ in
            try? await Task.sleep(for: .seconds(3))
            return .done(true)
        }.start()
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .refused("Essai n’a pas répondu."))
    }

    @Test func garbageIsIgnored() throws {
        defer { unlink(socket.path) }
        try AgentListener(socket: socket) { _ in .done(true) }.start()
        let garbage = try socket.connect(timeout: 1)
        #expect(garbage.send(["pas", "un", "appel"]))
        #expect(garbage.receive(AgentReply.self) == nil)
        garbage.close()
        #expect(!garbage.send(["fermé"]))
        #expect(!garbage.send(Double.nan))
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .done(true))
    }

    @Test func onlyOneAppListens() throws {
        defer { unlink(socket.path) }
        let listener = AgentListener(socket: socket) { _ in .done(1) }
        try listener.start()
        #expect(throws: AgentSocket.Failure.alreadyInUse) {
            try AgentListener(socket: socket) { _ in .done(2) }.start()
        }
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .done(1))
    }

    @Test func aLeftoverSocketIsReplaced() throws {
        defer { unlink(socket.path) }
        FileManager.default.createFile(atPath: socket.path, contents: nil)
        try AgentListener(socket: socket) { _ in .done(3) }.start()
        #expect(client().send(AgentCall(tool: "a", arguments: .null)) == .done(3))
    }

    @Test func impossiblePathsAreRefused() {
        let long = AgentSocket(path: "/tmp/" + String(repeating: "a", count: 120))
        #expect(throws: AgentSocket.Failure.pathTooLong) { try long.listen() }
        #expect(throws: AgentSocket.Failure.system(ENOENT)) { try AgentSocket(path: "/nulle/part/a.sock").listen() }
        #expect(AgentSocket.standard().path.hasSuffix("/agent.sock"))
    }

    @Test func aProcessForwardsItsLinesToTheApp() throws {
        defer { unlink(socket.path) }
        try AgentListener(socket: socket) { .done([.string($0.tool)]) }.start()
        var lines = [#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#, #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"look"}}"#]
        var written: [JSONValue?] = []
        AgentProcess.serve(SampleTool.self, version: "3", socket: socket, launch: {}, lines: { lines.isEmpty ? nil : lines.removeFirst() }) { written.append(JSONValue.parse($0)) }
        #expect(written.count == 2)
        #expect(written.first??["result"]?["serverInfo"] == ["name": "essai", "title": "Essai", "version": "3"])
        #expect(written.last??["result"]?["content"] == [["type": "text", "text": "[\"look\"]"]])
    }

    @Test func theArgumentAsksForTheServer() {
        #expect(AgentProcess.isRequested(by: ["/x/App", "mcp"]))
        #expect(!AgentProcess.isRequested(by: ["/x/App"]))
        #expect(!AgentProcess.isRequested(by: ["mcp", "-NSDocumentRevisionsDebugMode"]))
        #expect(!AgentProcess.isRequested())
    }

    @Test func openingAMissingAppGivesUp() {
        AgentProcess.openApp(at: URL(fileURLWithPath: "/nulle/part/Rien.app"))
    }
}
