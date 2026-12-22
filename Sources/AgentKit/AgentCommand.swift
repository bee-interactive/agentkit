import AppKit

public enum AgentCommand: CaseIterable, Sendable {
    case claudeCode
    case codex

    public var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    public func line(for app: AgentApp, executable: String) -> String {
        let program = executable.contains(" ") ? "\"\(executable)\"" : executable
        return switch self {
        case .claudeCode: "claude mcp add --scope user \(app.name) -- \(program) mcp"
        case .codex: "codex mcp add \(app.name) -- \(program) mcp"
        }
    }

    public func copy(for app: AgentApp, executable: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(line(for: app, executable: executable), forType: .string)
    }
}
