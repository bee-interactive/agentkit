import Foundation
import Testing
@testable import AgentKit

struct MCPServerTests {
    let server = MCPServer(SampleTool.self, version: "1.2.3") { call in
        call.tool == "look" ? .done(["echo": call.arguments]) : .refused("Non")
    }

    func ask(_ request: JSONValue) throws -> JSONValue {
        let reply = try #require(server.respond(to: request.text))
        #expect(!reply.contains("\n"))
        let message = try #require(JSONValue.parse(reply))
        #expect(message["jsonrpc"] == "2.0")
        return message
    }

    @Test(arguments: MCPServer.handshakeVersions)
    func handshakeKeepsAKnownVersion(version: String) throws {
        let reply = try ask(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": .string(version), "capabilities": [:]]])
        #expect(reply["id"] == 1)
        #expect(reply["result"]?["protocolVersion"] == .string(version))
        #expect(reply["result"]?["capabilities"] == ["tools": [:]])
        #expect(reply["result"]?["serverInfo"] == ["name": "essai", "title": "Essai", "version": "1.2.3"])
        #expect(reply["result"]?["resultType"] == nil)
    }

    @Test func handshakeOffersTheLatestToUnknownClients() throws {
        #expect(try ask(["jsonrpc": "2.0", "id": "a", "method": "initialize", "params": ["protocolVersion": "1900-01-01"]])["result"]?["protocolVersion"] == "2025-11-25")
        #expect(try ask(["jsonrpc": "2.0", "id": "a", "method": "initialize"])["result"]?["protocolVersion"] == "2025-11-25")
    }

    @Test func discoveryDescribesTheServer() throws {
        let reply = try ask(["jsonrpc": "2.0", "id": "d", "method": "server/discover", "params": ["_meta": [:]]])
        let result = try #require(reply["result"])
        #expect(result["supportedVersions"] == ["2026-07-28"])
        #expect(result["resultType"] == "complete")
        #expect(result["ttlMs"] == 300_000)
        #expect(result["cacheScope"] == "public")
        #expect(result["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "essai")
        #expect(result["instructions"] == "Mode d’emploi")
    }

    @Test func currentVersionTravelsWithEachRequest() throws {
        let meta: JSONValue = ["io.modelcontextprotocol/protocolVersion": "2026-07-28"]
        let listed = try ask(["jsonrpc": "2.0", "id": 4, "method": "tools/list", "params": ["_meta": meta]])
        #expect(listed["result"]?["resultType"] == "complete")
        #expect(listed["result"]?["tools"]?.array?.count == 2)
        let refused = try ask(["jsonrpc": "2.0", "id": 5, "method": "tools/list", "params": ["_meta": ["io.modelcontextprotocol/protocolVersion": "2031-01-01"]]])
        #expect(refused["error"]?["code"] == -32022)
        #expect(refused["error"]?["data"] == ["supported": ["2026-07-28"], "requested": "2031-01-01"])
    }

    @Test func callsReachTheApp() throws {
        let done = try ask(["jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": ["name": "look", "arguments": ["a": 1]]])
        #expect(done["result"] == ["content": [["type": "text", "text": "{\"echo\":{\"a\":1}}"]], "isError": false])
        let bare = try ask(["jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": ["name": "look"]])
        #expect(bare["result"]?["content"] == [["type": "text", "text": "{\"echo\":{}}"]])
        let refused = try ask(["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": "erase", "arguments": [:]]])
        #expect(refused["result"] == ["content": [["type": "text", "text": "Non"]], "isError": true])
    }

    @Test func faultsFollowTheProtocol() throws {
        #expect(try ask(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "format_disk"]])["error"] == ["code": -32602, "message": "Outil inconnu : format_disk"])
        #expect(try ask(["jsonrpc": "2.0", "id": 1, "method": "tools/call"])["error"]?["code"] == -32602)
        #expect(try ask(["jsonrpc": "2.0", "id": 1, "method": "resources/list"])["error"] == ["code": -32601, "message": "Méthode inconnue : resources/list"])
        #expect(try ask(["jsonrpc": "2.0", "id": 3])["error"]?["code"] == -32600)
        #expect(try ask([1, 2])["error"]?["code"] == -32600)
        #expect(try ask(["jsonrpc": "2.0", "id": 1, "method": "ping"])["result"] == [:])
        let unreadable = try #require(server.respond(to: "{oops").flatMap(JSONValue.parse))
        #expect(unreadable["id"] == .null)
        #expect(unreadable["error"]?["code"] == -32700)
    }

    @Test func silentMessagesStaySilent() {
        #expect(server.respond(to: "  ") == nil)
        #expect(server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server.respond(to: #"{"jsonrpc":"2.0","id":9,"result":{}}"#) == nil)
        #expect(server.respond(to: #"{"jsonrpc":"2.0","id":9,"error":{}}"#) == nil)
    }

    @Test func servingAnswersLineByLineUntilTheEnd() {
        var lines = [#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#, "", #"{"jsonrpc":"2.0","id":2,"method":"ping"}"#]
        var written: [String] = []
        server.serve(lines: { lines.isEmpty ? nil : lines.removeFirst() }) { written.append($0) }
        #expect(written == [#"{"id":1,"jsonrpc":"2.0","result":{}}"#, #"{"id":2,"jsonrpc":"2.0","result":{}}"#])
    }

    @Test func definitionsDescribeTheTool() {
        #expect(SampleTool.erase.definition == [
            "name": "erase",
            "title": "Effacer",
            "description": "Résumé de erase",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "name": ["type": "string", "description": "Nom"],
                    "size": ["type": "string", "enum": ["small", "large"], "description": "Taille"],
                    "color": ["type": ["string", "null"], "enum": ["red", .null], "description": "Couleur"],
                    "bold": ["type": "boolean"],
                    "count": ["type": "integer"],
                ],
                "required": ["name"],
                "additionalProperties": false,
            ],
            "annotations": ["title": "Effacer", "readOnlyHint": false, "destructiveHint": true, "openWorldHint": false],
        ])
        #expect(SampleTool.look.definition["annotations"]?["readOnlyHint"] == true)
        #expect(SampleTool.choice(["a"]) == ["type": "string", "enum": ["a"]])
    }

    @Test func jsonValuesKeepTheirExactContent() throws {
        let text = #"{"a":[1,2.10,true,null,"é\n\"x\""],"b":{"c":0.1}}"#
        let value = try #require(JSONValue.parse(text))
        #expect(value["b"]?["c"] == .number(Decimal(string: "0.1")!))
        #expect(value["a"]?.array?.count == 5)
        #expect(value.text == #"{"a":[1,2.1,true,null,"é\n\"x\""],"b":{"c":0.1}}"#)
        #expect(value.string == nil)
        #expect(value.array == nil)
        #expect(JSONValue.string("x").object == nil)
        #expect(JSONValue.number(.nan).text == "null")
    }
}
