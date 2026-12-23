import Foundation
import IronTomatoCore
import os

/// Serializes every access to `HelperEngine` and drives its deadlines and hosts reconciliation.
final class HelperService: NSObject, HelperXPCProtocol {
    private let queue = DispatchQueue(label: "com.irontomato.helper.queue", qos: .userInitiated)
    private let engine: HelperEngine
    private let logger = Logger(subsystem: "com.irontomato.helper", category: "service")
    private var timer: DispatchSourceTimer?
    private var reconcileTicks = 0

    init(engine: HelperEngine) {
        self.engine = engine
        super.init()
    }

    func start() {
        queue.async { [weak self] in
            self?.engine.bootstrap()
        }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250), leeway: .milliseconds(80))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.engine.tick()
            self.reconcileTicks += 1
            if self.reconcileTicks >= 12 {
                self.reconcileTicks = 0
                self.engine.reconcileHosts()
            }
        }
        timer.resume()
        self.timer = timer
    }

    func fetchState(withReply reply: @escaping (Data) -> Void) {
        queue.async {
            self.send(self.engine.fetchReply(), to: reply)
        }
    }

    func startWork(_ requestData: Data, withReply reply: @escaping (Data) -> Void) {
        queue.async {
            let result = self.engine.startReply(requestData: requestData)
            if let error = result.error {
                self.logger.info("start rejected: \(error, privacy: .public)")
            }
            self.send(result, to: reply)
        }
    }

    func cancelWork(withReply reply: @escaping (Data) -> Void) {
        queue.async {
            let result = self.engine.cancelReply()
            if let error = result.error {
                self.logger.info("cancel rejected: \(error, privacy: .public)")
            }
            self.send(result, to: reply)
        }
    }

    private func send(_ reply: HelperReply, to block: (Data) -> Void) {
        do {
            block(try WireCoding.encode(reply))
        } catch {
            logger.error("reply encoding failed: \(error.localizedDescription, privacy: .public)")
            block(Data())
        }
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let service: HelperService

    init(service: HelperService) {
        self.service = service
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: HelperXPCProtocol.self)
        newConnection.exportedObject = service
        newConnection.resume()
        return true
    }
}
