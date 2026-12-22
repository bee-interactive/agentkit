import Foundation

public struct AgentArguments: Sendable {
    public let values: [String: JSONValue]

    public init(_ call: AgentCall, for tool: some AgentTool) throws(AgentProblem) {
        let values = call.arguments.object ?? [:]
        let known = tool.properties
        if let stranger = values.keys.sorted().first(where: { known[$0] == nil }) {
            throw AgentProblem("Paramètre inconnu : \(stranger).")
        }
        if let missing = tool.required.first(where: { values[$0] == nil }) {
            throw AgentProblem("Paramètre manquant : \(missing).")
        }
        self.values = values
    }

    public func contains(_ name: String) -> Bool {
        values[name] != nil
    }

    public func isNull(_ name: String) -> Bool {
        values[name] == .null
    }

    public func string(_ name: String) throws(AgentProblem) -> String? {
        switch values[name] {
        case nil, .null: return nil
        case let .string(text): return text
        case let .number(number): return number.description
        default: throw AgentProblem("\(name) doit être un texte.")
        }
    }

    public func bool(_ name: String) throws(AgentProblem) -> Bool? {
        switch values[name] {
        case nil, .null: return nil
        case let .bool(flag): return flag
        default: throw AgentProblem("\(name) doit être true ou false.")
        }
    }

    public func integer(_ name: String, in bounds: ClosedRange<Int>) throws(AgentProblem) -> Int? {
        switch values[name] {
        case nil, .null: return nil
        case let .number(number):
            let integer = NSDecimalNumber(decimal: number).intValue
            guard Decimal(integer) == number, bounds.contains(integer) else {
                break
            }
            return integer
        default: break
        }
        throw AgentProblem("\(name) doit être un entier entre \(bounds.lowerBound) et \(bounds.upperBound).")
    }

    public func choice<Value>(_ name: String, among choices: [String: Value]) throws(AgentProblem) -> Value? {
        guard let text = try string(name) else {
            return nil
        }
        guard let value = choices[text] else {
            throw AgentProblem("\(name) accepte : \(choices.keys.sorted().joined(separator: ", ")).")
        }
        return value
    }

    public func clearableChoice<Value>(_ name: String, among choices: [String: Value]) throws(AgentProblem) -> Value?? {
        guard !isNull(name) else {
            return .some(nil)
        }
        return try choice(name, among: choices).map(Optional.some)
    }
}
