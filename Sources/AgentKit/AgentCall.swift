public struct AgentCall: Codable, Hashable, Sendable {
    public let tool: String
    public let arguments: JSONValue

    public init(tool: String, arguments: JSONValue) {
        self.tool = tool
        self.arguments = arguments
    }
}

public enum AgentReply: Codable, Hashable, Sendable {
    case done(JSONValue)
    case refused(String)
}

public struct AgentProblem: Error, Hashable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}
