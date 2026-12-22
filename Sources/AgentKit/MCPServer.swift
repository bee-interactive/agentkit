public struct MCPServer: Sendable {
    public static let currentVersion = "2026-07-28"
    public static let handshakeVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let versionKey = "io.modelcontextprotocol/protocolVersion"
    static let serverKey = "io.modelcontextprotocol/serverInfo"

    enum Fault: Int, Error {
        case unreadable = -32700
        case invalidRequest = -32600
        case unknownMethod = -32601
        case invalidParameters = -32602
        case unsupportedVersion = -32022
    }

    let info: JSONValue
    let instructions: String
    let names: Set<String>
    let definitions: [JSONValue]
    let perform: @Sendable (AgentCall) -> AgentReply

    public init<Tool: AgentTool>(_ tools: Tool.Type, version: String, perform: @escaping @Sendable (AgentCall) -> AgentReply) {
        info = ["name": .string(Tool.app.name), "title": .string(Tool.app.title), "version": .string(version)]
        instructions = Tool.instructions
        names = Set(Tool.allCases.map(\.rawValue))
        definitions = Tool.allCases.map(\.definition)
        self.perform = perform
    }

    public func serve(lines: () -> String?, write: (String) -> Void) {
        while let line = lines() {
            if let reply = respond(to: line) {
                write(reply)
            }
        }
    }

    public func respond(to line: String) -> String? {
        guard line.contains(where: { !$0.isWhitespace }) else {
            return nil
        }
        guard let message = JSONValue.parse(line) else {
            return Self.failure(.null, .unreadable, "JSON illisible")
        }
        guard let method = message["method"]?.string else {
            let isReply = message["result"] != nil || message["error"] != nil
            return isReply ? nil : Self.failure(message["id"] ?? .null, .invalidRequest, "Requête invalide")
        }
        guard let id = message["id"] else {
            return nil
        }
        let parameters = message["params"] ?? .object([:])
        let requested = parameters["_meta"]?[Self.versionKey]?.string
        if let requested, requested != Self.currentVersion {
            return Self.failure(id, .unsupportedVersion, "Unsupported protocol version", data: [
                "supported": [.string(Self.currentVersion)],
                "requested": .string(requested),
            ])
        }
        switch result(of: method, parameters) {
        case var .success(result):
            if requested != nil || method == "server/discover" {
                result["resultType"] = "complete"
                result["_meta"] = [Self.serverKey: info]
            }
            return JSONValue.object(["jsonrpc": "2.0", "id": id, "result": .object(result)]).text
        case let .failure(fault):
            let subject = fault == .unknownMethod ? "Méthode inconnue : \(method)" : "Outil inconnu : \(parameters["name"]?.string ?? "")"
            return Self.failure(id, fault, subject)
        }
    }

    func result(of method: String, _ parameters: JSONValue) -> Result<[String: JSONValue], Fault> {
        switch method {
        case "initialize":
            let asked = parameters["protocolVersion"]?.string
            let agreed = Self.handshakeVersions.first { $0 == asked } ?? Self.handshakeVersions[0]
            return .success([
                "protocolVersion": .string(agreed),
                "capabilities": ["tools": [:]],
                "serverInfo": info,
                "instructions": .string(instructions),
            ])
        case "server/discover":
            return .success(Self.cacheable([
                "supportedVersions": [.string(Self.currentVersion)],
                "capabilities": ["tools": [:]],
                "instructions": .string(instructions),
            ]))
        case "ping":
            return .success([:])
        case "tools/list":
            return .success(Self.cacheable(["tools": .array(definitions)]))
        case "tools/call":
            guard let name = parameters["name"]?.string, names.contains(name) else {
                return .failure(.invalidParameters)
            }
            let (text, isError) = switch perform(AgentCall(tool: name, arguments: parameters["arguments"] ?? .object([:]))) {
            case let .done(value): (value.text, false)
            case let .refused(message): (message, true)
            }
            return .success(["content": [["type": "text", "text": .string(text)]], "isError": .bool(isError)])
        default:
            return .failure(.unknownMethod)
        }
    }

    static func cacheable(_ result: [String: JSONValue]) -> [String: JSONValue] {
        var result = result
        result["ttlMs"] = 300_000
        result["cacheScope"] = "public"
        return result
    }

    static func failure(_ id: JSONValue, _ fault: Fault, _ message: String, data: JSONValue? = nil) -> String {
        var error: [String: JSONValue] = ["code": .number(.init(fault.rawValue)), "message": .string(message)]
        error["data"] = data
        return JSONValue.object(["jsonrpc": "2.0", "id": id, "error": .object(error)]).text
    }
}
