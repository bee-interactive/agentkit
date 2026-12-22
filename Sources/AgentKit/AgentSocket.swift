import Darwin
import Foundation

public struct AgentSocket: Hashable, Sendable {
    public enum Failure: Error, Hashable {
        case pathTooLong
        case alreadyInUse
        case system(Int32)
    }

    static let messageLimit = 64 * 1024 * 1024

    public let path: String

    public init(path: String) {
        self.path = path
    }

    public static func standard() -> AgentSocket {
        AgentSocket(path: NSHomeDirectory() + "/agent.sock")
    }

    func connect(timeout: Int) throws(Failure) -> AgentConnection {
        let descriptor = try open(Darwin.connect)
        let connection = AgentConnection(descriptor: descriptor)
        connection.setTimeout(timeout)
        return connection
    }

    func listen() throws(Failure) -> Int32 {
        if let current = try? connect(timeout: 1) {
            current.close()
            throw .alreadyInUse
        }
        unlink(path)
        let descriptor = try open(Darwin.bind)
        guard chmod(path, 0o600) == 0, Darwin.listen(descriptor, 16) == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw .system(code)
        }
        return descriptor
    }

    func open(_ attach: (Int32, UnsafePointer<sockaddr>?, socklen_t) -> Int32) throws(Failure) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw .pathTooLong
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        var enabled: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { attach(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard status == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw .system(code)
        }
        return descriptor
    }
}

struct AgentConnection: Sendable {
    let descriptor: Int32

    func setTimeout(_ seconds: Int) {
        var limit = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    }

    func close() {
        Darwin.close(descriptor)
    }

    func send(_ value: some Encodable) -> Bool {
        guard var data = try? JSONEncoder().encode(value) else {
            return false
        }
        data.append(UInt8(ascii: "\n"))
        return data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + sent, buffer.count - sent)
                guard count > 0 else {
                    return false
                }
                sent += count
            }
            return true
        }
    }

    func receive<Value: Decodable>(_ type: Value.Type) -> Value? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while data.last != UInt8(ascii: "\n") {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            guard count > 0, data.count + count <= AgentSocket.messageLimit else {
                return nil
            }
            data.append(contentsOf: buffer.prefix(count))
        }
        return try? JSONDecoder().decode(type, from: data)
    }
}

public final class AgentListener: Sendable {
    let socket: AgentSocket
    let perform: @Sendable (AgentCall) async -> AgentReply

    public init(socket: AgentSocket, perform: @escaping @Sendable (AgentCall) async -> AgentReply) {
        self.socket = socket
        self.perform = perform
    }

    public func start() throws(AgentSocket.Failure) {
        let descriptor = try socket.listen()
        Thread.detachNewThread { [self] in
            while true {
                let client = accept(descriptor, nil, nil)
                guard client >= 0 else {
                    usleep(100_000)
                    continue
                }
                serve(AgentConnection(descriptor: client))
            }
        }
    }

    func serve(_ connection: AgentConnection) {
        var enabled: Int32 = 1
        setsockopt(connection.descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        connection.setTimeout(5)
        DispatchQueue.global().async { [self] in
            guard let call = connection.receive(AgentCall.self) else {
                connection.close()
                return
            }
            Task {
                _ = connection.send(await perform(call))
                connection.close()
            }
        }
    }
}

public struct AgentClient: Sendable {
    let app: AgentApp
    let socket: AgentSocket
    let launchTimeout: Duration
    let replyTimeout: Int
    let launch: @Sendable () -> Void

    public init(app: AgentApp, socket: AgentSocket, launchTimeout: Duration = .seconds(15), replyTimeout: Int = 30, launch: @escaping @Sendable () -> Void) {
        self.app = app
        self.socket = socket
        self.launchTimeout = launchTimeout
        self.replyTimeout = replyTimeout
        self.launch = launch
    }

    public func send(_ call: AgentCall) -> AgentReply {
        guard let connection = connection() else {
            return .refused("\(app.title) ne s’est pas ouvert.")
        }
        defer {
            connection.close()
        }
        guard connection.send(call), let reply = connection.receive(AgentReply.self) else {
            return .refused("\(app.title) n’a pas répondu.")
        }
        return reply
    }

    func connection() -> AgentConnection? {
        if let connection = try? socket.connect(timeout: replyTimeout) {
            return connection
        }
        launch()
        let deadline = ContinuousClock.now + launchTimeout
        while ContinuousClock.now < deadline {
            usleep(50_000)
            if let connection = try? socket.connect(timeout: replyTimeout) {
                return connection
            }
        }
        return nil
    }
}
