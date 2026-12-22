import AgentKit

enum SampleTool: String, AgentTool {
    case look
    case erase

    static let app = AgentApp(name: "essai", title: "Essai")
    static let instructions = "Mode d’emploi"

    var title: String {
        self == .look ? "Regarder" : "Effacer"
    }

    var summary: String {
        "Résumé de \(rawValue)"
    }

    var isReadOnly: Bool {
        self == .look
    }

    var isDestructive: Bool {
        self == .erase
    }

    var required: [String] {
        self == .look ? [] : ["name"]
    }

    var properties: [String: JSONValue] {
        [
            "name": Self.field("string", "Nom"),
            "size": Self.choice(["small", "large"], "Taille"),
            "color": Self.clearableChoice(["red"], "Couleur"),
            "bold": ["type": "boolean"],
            "count": ["type": "integer"],
        ]
    }
}
