import Foundation
import os

/// Daemon logic without XPC or launchd, so the whole session lifecycle can be tested
/// against temporary files. In production it is driven by `HelperService` on one serial queue.
public final class HelperEngine {
    public let stateDirectory: URL
    public let stateFileURL: URL

    private let hosts: HostsManager
    private let logger = Logger(subsystem: "com.irontomato.helper", category: "engine")

    private var state: SessionState
    private var stateError: String?
    private var syncError: String?

    public var blockingError: String? {
        stateError ?? syncError
    }

    public init(
        stateDirectory: URL,
        hostsFileURL: URL,
        backupURL: URL? = nil,
        flushDNS: @escaping () -> Void = HostsManager.systemFlushDNS
    ) {
        self.stateDirectory = stateDirectory
        self.stateFileURL = stateDirectory.appendingPathComponent("state.json")
        self.hosts = HostsManager(fileURL: hostsFileURL, backupURL: backupURL, flushDNS: flushDNS)
        self.state = SessionState.idle()
        loadState()
    }

    /// Call once at daemon start: catches up missed deadlines and reconciles hosts.
    public func bootstrap(now: Date = Date()) {
        advance(now: now)
        syncHosts()
    }

    /// Called by the periodic timer. Only touches hosts when a phase actually changes.
    public func tick(now: Date = Date()) {
        advance(now: now)
    }

    /// Re-asserts the managed hosts section if another process changed the file.
    public func reconcileHosts() {
        syncHosts()
    }

    public func fetchReply(now: Date = Date()) -> HelperReply {
        advance(now: now)
        return reply(error: nil)
    }

    public func startReply(requestData: Data, now: Date = Date()) -> HelperReply {
        advance(now: now)
        let request: StartRequest
        do {
            request = try WireCoding.decode(StartRequest.self, from: requestData)
        } catch {
            return reply(error: "Некорректный запрос запуска.")
        }

        var next = state
        do {
            try next.start(request, now: now)
        } catch {
            return reply(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }

        guard persist(next) else {
            return reply(error: stateError ?? "Не удалось сохранить состояние помощника.")
        }
        state = next
        logger.info("work started: domains=\(next.blocklist.count, privacy: .public) restIsLong=\(next.plannedRestIsLong == true, privacy: .public)")
        syncHosts()
        return reply(error: nil)
    }

    /// Cancels a work interval or ends a rest early. Both return to idle without waiting.
    public func cancelReply(now: Date = Date()) -> HelperReply {
        advance(now: now)
        var next = state
        switch state.phase {
        case .working:
            next.cancelWork()
        case .resting:
            next.resetRest()
        case .idle:
            return reply(error: "Сейчас нет активного таймера.")
        }

        guard persist(next) else {
            return reply(error: stateError ?? "Не удалось сохранить состояние помощника.")
        }
        let action = state.phase == .working ? "work cancelled" : "rest reset"
        state = next
        logger.info("\(action, privacy: .public) completedWorks=\(next.completedWorks, privacy: .public)")
        syncHosts()
        return reply(error: nil)
    }

    /// Removes the managed hosts section and all state. Used by `--cleanup` on uninstall.
    public func cleanup() throws {
        try hosts.sync(domains: [])
        state = .idle()
        stateError = nil
        syncError = nil
        try? FileManager.default.removeItem(at: stateDirectory)
    }

    // MARK: - Private

    private func loadState() {
        guard FileManager.default.fileExists(atPath: stateFileURL.path) else { return }
        do {
            let data = try Data(contentsOf: stateFileURL)
            let decoded = try WireCoding.decode(SessionState.self, from: data)
            state = decoded.sanitizedForLoading()
        } catch {
            logger.error("state unreadable, starting idle and removing stale block: \(error.localizedDescription, privacy: .public)")
            let stamp = Int(Date().timeIntervalSince1970)
            let corruptURL = stateDirectory.appendingPathComponent("state.corrupt-\(stamp).json")
            try? FileManager.default.moveItem(at: stateFileURL, to: corruptURL)
            state = .idle()
        }
    }

    private func advance(now: Date) {
        var next = state
        guard next.advance(to: now) else { return }
        guard persist(next) else { return }
        state = next
        logger.info("phase -> \(next.phase.rawValue, privacy: .public) completedWorks=\(next.completedWorks, privacy: .public)")
        syncHosts()
    }

    private func persist(_ candidate: SessionState) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: stateDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try WireCoding.encode(candidate)
            try data.write(to: stateFileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateFileURL.path)
            stateError = nil
            return true
        } catch {
            stateError = "Не удалось сохранить состояние помощника: \(error.localizedDescription)"
            logger.error("state save failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func syncHosts() {
        do {
            try hosts.sync(domains: state.activeBlocklist)
            syncError = nil
        } catch {
            syncError = "Не удалось обновить блокировку сайтов: \(error.localizedDescription)"
            logger.error("hosts sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func reply(error: String?) -> HelperReply {
        HelperReply(state: state, blockingError: blockingError, error: error, helperVersion: HelperConstants.helperVersion)
    }
}
