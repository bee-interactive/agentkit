# AgentKit

Lets an assistant (Claude, Claude Code, Codex) use a macOS app over MCP. Used by [Documents](https://github.com/bee-interactive/documents). The messages shown to users and assistants are in French.

## How it works

The app's executable, launched with `mcp`, speaks MCP over standard input and output. It forwards each call to the app through a Unix socket in its container, and opens the app in the background if it is closed.

| File | Role |
| --- | --- |
| `AgentTool` | What an app describes: its name, its instructions, its tools |
| `AgentArguments` | Reads and checks arguments |
| `MCPServer` | Protocol: `2026-07-28`, and the handshake versions since `2024-11-05` |
| `AgentSocket` | Link between the `mcp` process and the app |
| `AgentProcess` | The executable's `mcp` mode |
| `ClaudeLink` | Connects to Claude Desktop, once its folder has been authorized |
| `AgentCommand` | Commands for Claude Code and Codex |

## Usage

```swift
.package(url: "https://github.com/bee-interactive/agentkit", from: "0.1.0")
```

The app needs the `com.apple.security.files.bookmarks.app-scope` entitlement.

```swift
@main
enum Launcher {
    static func main() {
        AgentProcess.isRequested() ? AgentProcess.serve(DocumentTool.self) : DocumentsApp.main()
    }
}
```

## Tests

```sh
swift test
```

## License

[MIT](LICENSE)
