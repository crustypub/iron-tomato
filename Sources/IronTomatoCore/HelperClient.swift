import Foundation

public enum HelperClientError: Error, LocalizedError {
    case noReply
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .noReply:
            return "Помощник не вернул ответ."
        case .timedOut:
            return "Помощник не отвечает."
        }
    }
}

/// Thin synchronous XPC client. Each call uses its own connection, so a helper restart
/// never leaves the app holding a dead proxy.
public final class HelperClient {
    public init() {}

    public func fetchState() throws -> HelperReply {
        try perform { proxy, reply in
            proxy.fetchState(withReply: reply)
        }
    }

    public func startWork(_ request: StartRequest) throws -> HelperReply {
        let data = try WireCoding.encode(request)
        return try perform { proxy, reply in
            proxy.startWork(data, withReply: reply)
        }
    }

    public func cancelWork() throws -> HelperReply {
        try perform { proxy, reply in
            proxy.cancelWork(withReply: reply)
        }
    }

    private func perform(_ invoke: (HelperXPCProtocol, @escaping (Data) -> Void) -> Void) throws -> HelperReply {
        let connection = NSXPCConnection(machServiceName: HelperConstants.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperXPCProtocol.self)
        connection.resume()
        defer { connection.invalidate() }

        let semaphore = DispatchSemaphore(value: 0)
        var replyData: Data?
        var connectionError: Error?

        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
            if connectionError == nil {
                connectionError = error
            }
            semaphore.signal()
        }) as? HelperXPCProtocol else {
            throw HelperClientError.noReply
        }

        invoke(proxy) { data in
            if replyData == nil {
                replyData = data
            }
            semaphore.signal()
        }

        guard semaphore.wait(timeout: .now() + 5) == .success else {
            throw HelperClientError.timedOut
        }
        if let connectionError {
            throw connectionError
        }
        guard let data = replyData else {
            throw HelperClientError.noReply
        }
        return try WireCoding.decode(HelperReply.self, from: data)
    }
}
