import Foundation
import Testing
@testable import AgentKit

struct AgentArgumentsTests {
    func arguments(_ values: JSONValue, for tool: SampleTool = .look) throws -> AgentArguments {
        try AgentArguments(AgentCall(tool: tool.rawValue, arguments: values), for: tool)
    }

    func problem(_ body: () throws -> Void) -> String? {
        do {
            try body()
            return nil
        } catch {
            return (error as? AgentProblem)?.message
        }
    }

    @Test func parametersAreCheckedAgainstTheTool() {
        #expect(problem { _ = try arguments([:], for: .erase) } == "Paramètre manquant : name.")
        #expect(problem { _ = try arguments(["zoom": 2]) } == "Paramètre inconnu : zoom.")
        #expect(problem { _ = try arguments("texte", for: .erase) } == "Paramètre manquant : name.")
        #expect(problem { _ = try arguments(.null) } == nil)
    }

    @Test func scalars() throws {
        let given = try arguments(["name": 12, "bold": true, "size": "small", "color": .null])
        #expect(try given.string("name") == "12")
        #expect(try given.string("color") == nil)
        #expect(try given.string("count") == nil)
        #expect(try given.bool("bold") == true)
        #expect(try given.bool("color") == nil)
        #expect(given.contains("color"))
        #expect(!given.contains("count"))
        #expect(given.isNull("color"))
        #expect(!given.isNull("count"))
        #expect(problem { _ = try given.string("bold") } == "bold doit être un texte.")
        #expect(problem { _ = try given.bool("size") } == "size doit être true ou false.")
    }

    @Test func choices() throws {
        let given = try arguments(["size": "small", "color": .null])
        #expect(try given.choice("size", among: ["small": 1, "large": 2]) == 1)
        #expect(try given.choice("count", among: ["small": 1]) == nil)
        #expect(problem { _ = try given.choice("size", among: ["b": 1, "a": 2]) } == "size accepte : a, b.")
        #expect(try given.clearableChoice("color", among: ["red": 1]) == .some(nil))
        #expect(try given.clearableChoice("size", among: ["small": 1]) == .some(1))
        #expect(try given.clearableChoice("count", among: ["small": 1]) == nil)
    }

    @Test func integersStayInBounds() throws {
        #expect(try arguments(["count": 4]).integer("count", in: 1...10) == 4)
        #expect(try arguments([:]).integer("count", in: 1...10) == nil)
        for wrong: JSONValue in [0, 11, .number(Decimal(string: "2.5")!), "3", .number(Decimal(string: "1e40")!)] {
            let given = try arguments(["count": wrong])
            #expect(problem { _ = try given.integer("count", in: 1...10) } == "count doit être un entier entre 1 et 10.")
        }
    }
}
