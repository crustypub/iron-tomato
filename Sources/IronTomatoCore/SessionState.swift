import Foundation

public enum Phase: String, Codable, Sendable {
    case idle
    case working
    case resting
}

public enum SessionError: Error, LocalizedError, Equatable {
    case notIdle
    case invalidWorkDuration
    case invalidRestDuration
    case invalidWorksPerSet
    case tooManyDomains
    case invalidDomain(String)

    public var errorDescription: String? {
        switch self {
        case .notIdle:
            return "Сессия уже идёт."
        case .invalidWorkDuration:
            return "Некорректная длительность рабочего интервала."
        case .invalidRestDuration:
            return "Некорректная длительность перерыва."
        case .invalidWorksPerSet:
            return "Некорректное число рабочих интервалов в сете."
        case .tooManyDomains:
            return "Слишком много доменов в списке."
        case .invalidDomain(let value):
            return "Не удалось распознать домен: «\(value)»."
        }
    }
}

public struct StartRequest: Codable, Equatable, Sendable {
    public var workSeconds: TimeInterval
    public var shortRestSeconds: TimeInterval
    public var longRestSeconds: TimeInterval
    public var worksPerSet: Int
    public var blocklist: [String]

    public init(
        workSeconds: TimeInterval,
        shortRestSeconds: TimeInterval,
        longRestSeconds: TimeInterval,
        worksPerSet: Int,
        blocklist: [String]
    ) {
        self.workSeconds = workSeconds
        self.shortRestSeconds = shortRestSeconds
        self.longRestSeconds = longRestSeconds
        self.worksPerSet = worksPerSet
        self.blocklist = blocklist
    }
}

public struct HelperReply: Codable, Equatable, Sendable {
    public var state: SessionState
    public var blockingError: String?
    public var error: String?
    public var helperVersion: String

    public init(state: SessionState, blockingError: String?, error: String?, helperVersion: String = HelperConstants.helperVersion) {
        self.state = state
        self.blockingError = blockingError
        self.error = error
        self.helperVersion = helperVersion
    }
}

/// Pure state machine. The helper is the only owner; the app only renders snapshots.
public struct SessionState: Codable, Equatable, Sendable {
    public static let maxDomains = 10_000
    public static let maxIntervalSeconds: TimeInterval = 24 * 60 * 60

    public var phase: Phase
    public var workEndsAt: Date?
    public var restEndsAt: Date?
    /// Completed work intervals since the last long rest.
    public var completedWorks: Int
    public var worksPerSet: Int
    public var plannedRestSeconds: TimeInterval?
    public var plannedRestIsLong: Bool?
    /// Normalized domains. Non-empty only while working.
    public var blocklist: [String]

    public init(completedWorks: Int = 0, worksPerSet: Int = 2) {
        self.phase = .idle
        self.completedWorks = completedWorks
        self.worksPerSet = worksPerSet
        self.blocklist = []
    }

    public static func idle() -> SessionState {
        SessionState()
    }

    public var isActive: Bool {
        phase != .idle
    }

    public var activeBlocklist: [String] {
        phase == .working ? blocklist : []
    }

    public mutating func start(_ request: StartRequest, now: Date) throws {
        guard phase == .idle else { throw SessionError.notIdle }
        guard request.workSeconds > 0, request.workSeconds <= Self.maxIntervalSeconds else {
            throw SessionError.invalidWorkDuration
        }
        guard request.shortRestSeconds > 0, request.longRestSeconds > 0,
              request.shortRestSeconds <= Self.maxIntervalSeconds,
              request.longRestSeconds <= Self.maxIntervalSeconds else {
            throw SessionError.invalidRestDuration
        }
        guard (1...20).contains(request.worksPerSet) else { throw SessionError.invalidWorksPerSet }
        guard request.blocklist.count <= Self.maxDomains else { throw SessionError.tooManyDomains }

        var normalized = Set<String>()
        for raw in request.blocklist {
            guard let domain = DomainNormalizer.normalize(raw) else {
                throw SessionError.invalidDomain(raw)
            }
            normalized.insert(domain)
        }

        let nextIsLong = (completedWorks + 1) >= request.worksPerSet
        phase = .working
        workEndsAt = now.addingTimeInterval(request.workSeconds)
        restEndsAt = nil
        worksPerSet = request.worksPerSet
        plannedRestIsLong = nextIsLong
        plannedRestSeconds = nextIsLong ? request.longRestSeconds : request.shortRestSeconds
        blocklist = normalized.sorted()
    }

    public mutating func cancelWork() {
        guard phase == .working else { return }
        phase = .idle
        workEndsAt = nil
        restEndsAt = nil
        plannedRestSeconds = nil
        plannedRestIsLong = nil
        blocklist = []
    }

    /// Ends a rest early as if it had run its full course: a skipped long rest closes the set.
    public mutating func resetRest() {
        guard phase == .resting else { return }
        if plannedRestIsLong == true {
            completedWorks = 0
        }
        phase = .idle
        workEndsAt = nil
        restEndsAt = nil
        plannedRestSeconds = nil
        plannedRestIsLong = nil
        blocklist = []
    }

    /// State comes back from a root-owned file on disk. Drop anything that could inject
    /// hosts lines or leave a phase without a deadline (which would block forever).
    public func sanitizedForLoading() -> SessionState {
        let safeCompleted = max(0, completedWorks)
        let safePerSet = min(max(worksPerSet, 1), 20)
        var clean = SessionState(completedWorks: safeCompleted, worksPerSet: safePerSet)
        switch phase {
        case .working:
            guard let workEndsAt else { return clean }
            clean.phase = .working
            clean.workEndsAt = workEndsAt
            clean.plannedRestIsLong = plannedRestIsLong == true
            clean.plannedRestSeconds = plannedRestSeconds.map { min(max($0, 0), Self.maxIntervalSeconds) }
            clean.blocklist = DomainNormalizer.parseLines(blocklist).domains
            return clean
        case .resting:
            guard let restEndsAt else { return clean }
            clean.phase = .resting
            clean.restEndsAt = restEndsAt
            clean.plannedRestIsLong = plannedRestIsLong == true
            return clean
        case .idle:
            return clean
        }
    }

    /// Applies every transition whose deadline has passed. Missed deadlines (sleep, reboot)
    /// are caught up in one call, so the state never stays stuck in a past phase.
    @discardableResult
    public mutating func advance(to now: Date) -> Bool {
        let before = self
        if phase == .working, let workEndsAt {
            if now >= workEndsAt {
                let restSeconds = plannedRestSeconds ?? 0
                completedWorks += 1
                restEndsAt = workEndsAt.addingTimeInterval(restSeconds)
                self.workEndsAt = nil
                blocklist = []
                phase = .resting
            }
        }
        if phase == .resting, let restEndsAt, now >= restEndsAt {
            if plannedRestIsLong == true {
                completedWorks = 0
            }
            phase = .idle
            self.restEndsAt = nil
            plannedRestSeconds = nil
            plannedRestIsLong = nil
        }
        return self != before
    }
}
