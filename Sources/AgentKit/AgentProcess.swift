import AppKit

public enum AgentProcess {
    public static let argument = "mcp"

    public static func isRequested(by arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.dropFirst().first == argument
    }

    public static func serve<Tool: AgentTool>(
        _ tools: Tool.Type,
        version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
        socket: AgentSocket = .standard(),
        launch: @escaping @Sendable () -> Void = { openApp(at: Bundle.main.bundleURL) },
        lines: () -> String? = { readLine() },
        write: (String) -> Void = { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) }
    ) {
        let client = AgentClient(app: Tool.app, socket: socket, launch: launch)
        MCPServer(tools, version: version) { client.send($0) }.serve(lines: lines, write: write)
    }

    public static func openApp(at bundle: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.promptsUserIfNeeded = false
        let opened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, _ in
            opened.signal()
        }
        opened.wait()
    }
}
