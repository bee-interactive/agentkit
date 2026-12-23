# AgentKit

Ce qui permet à un assistant (Claude, Claude Code, Codex) d'utiliser une app macOS par MCP. Utilisé par Documents.

## Fonctionnement

L'exécutable de l'app, lancé avec `mcp`, parle MCP sur l'entrée et la sortie standard. Il transmet chaque appel à l'app par un socket Unix placé dans son conteneur, et l'ouvre en arrière-plan si elle est fermée.

| Fichier | Rôle |
| --- | --- |
| `AgentTool` | Ce qu'une app décrit : son nom, son mode d'emploi, ses outils |
| `AgentArguments` | Lecture et vérification des paramètres |
| `MCPServer` | Protocole : `2026-07-28`, et les versions à poignée de main depuis `2024-11-05` |
| `AgentSocket` | Liaison entre le processus `mcp` et l'app |
| `AgentProcess` | Le mode `mcp` de l'exécutable |
| `ClaudeLink` | Branchement dans Claude Desktop, après autorisation de son dossier |
| `AgentCommand` | Commandes pour Claude Code et Codex |

## Utilisation

```swift
.package(url: "https://github.com/bee-interactive/agentkit", from: "0.1.0")
```

L'app a besoin de l'autorisation `com.apple.security.files.bookmarks.app-scope`.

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

## Licence

[MIT](LICENSE)
