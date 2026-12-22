public struct AgentApp: Hashable, Sendable {
    public let name: String
    public let title: String

    public init(name: String, title: String) {
        self.name = name
        self.title = title
    }
}

public protocol AgentTool: RawRepresentable<String>, CaseIterable, Hashable, Sendable {
    static var app: AgentApp { get }
    static var instructions: String { get }
    var title: String { get }
    var summary: String { get }
    var isReadOnly: Bool { get }
    var isDestructive: Bool { get }
    var required: [String] { get }
    var properties: [String: JSONValue] { get }
}

extension AgentTool {
    public var definition: JSONValue {
        [
            "name": .string(rawValue),
            "title": .string(title),
            "description": .string(summary),
            "inputSchema": [
                "type": "object",
                "properties": .object(properties),
                "required": .array(required.map(JSONValue.string)),
                "additionalProperties": false,
            ],
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(isReadOnly),
                "destructiveHint": .bool(isDestructive),
                "openWorldHint": false,
            ],
        ]
    }

    public static func field(_ type: String, _ description: String) -> JSONValue {
        ["type": .string(type), "description": .string(description)]
    }

    public static func choice(_ values: [String], _ description: String? = nil) -> JSONValue {
        var choice: [String: JSONValue] = ["type": "string", "enum": .array(values.map(JSONValue.string))]
        choice["description"] = description.map(JSONValue.string)
        return .object(choice)
    }

    public static func clearableChoice(_ values: [String], _ description: String) -> JSONValue {
        ["type": ["string", "null"], "enum": .array(values.map(JSONValue.string) + [.null]), "description": .string(description)]
    }
}
