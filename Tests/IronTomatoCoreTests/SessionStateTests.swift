import Foundation
import Testing
@testable import IronTomatoCore

@Suite struct SessionStateTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func request(work: TimeInterval = 100, shortRest: TimeInterval = 20, longRest: TimeInterval = 50, perSet: Int = 2, domains: [String] = ["YouTube.com", "https://www.reddit.com/r/all"]) -> StartRequest {
        StartRequest(workSeconds: work, shortRestSeconds: shortRest, longRestSeconds: longRest, worksPerSet: perSet, blocklist: domains)
    }

    @Test func startEntersWorkingWithNormalizedSnapshot() throws {
        var state = SessionState.idle()
        #expect(state.advance(to: start) == false)
        #expect(state.phase == .idle)

        try state.start(request(), now: start)

        #expect(state.phase == .working)
        #expect(state.workEndsAt == start.addingTimeInterval(100))
        #expect(state.blocklist == ["reddit.com", "youtube.com"])
        #expect(state.activeBlocklist == ["reddit.com", "youtube.com"])
        #expect(state.completedWorks == 0)
        #expect(state.plannedRestIsLong == false)
        #expect(state.plannedRestSeconds == 20)
        #expect(state.restEndsAt == nil)
    }

    @Test func startIsRejectedUnlessIdle() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)

        #expect(throws: SessionError.notIdle) {
            try state.start(request(), now: start.addingTimeInterval(1))
        }
    }

    @Test func invalidRequestsAreRejectedWithoutMutation() {
        let invalid: [StartRequest] = [
            request(work: 0),
            request(work: -5),
            request(work: SessionState.maxIntervalSeconds + 1),
            request(shortRest: 0),
            request(longRest: 0),
            request(perSet: 0),
            request(perSet: 21),
            request(domains: ["youtube.com", "bad domain"]),
            request(domains: Array(repeating: "example.com", count: SessionState.maxDomains + 1)),
        ]
        for candidate in invalid {
            var state = SessionState.idle()
            #expect(throws: (any Error).self) {
                try state.start(candidate, now: start)
            }
            #expect(state == SessionState.idle())
        }
    }

    @Test func shortRestEndsInIdleAndKeepsCompletedCount() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)

        #expect(state.advance(to: start.addingTimeInterval(99.9)) == false)
        #expect(state.phase == .working)

        #expect(state.advance(to: start.addingTimeInterval(100)) == true)
        #expect(state.phase == .resting)
        #expect(state.restEndsAt == start.addingTimeInterval(120))
        #expect(state.completedWorks == 1)
        #expect(state.blocklist.isEmpty)
        #expect(state.activeBlocklist.isEmpty)
        #expect(state.workEndsAt == nil)

        #expect(state.advance(to: start.addingTimeInterval(119.9)) == false)
        #expect(state.advance(to: start.addingTimeInterval(120)) == true)
        #expect(state.phase == .idle)
        #expect(state.completedWorks == 1)
        #expect(state.restEndsAt == nil)
        #expect(state.plannedRestIsLong == nil)
    }

    @Test func secondWorkGetsLongRestThenResetsSet() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)
        state.advance(to: start.addingTimeInterval(100))
        state.advance(to: start.addingTimeInterval(120))
        #expect(state.phase == .idle)
        #expect(state.completedWorks == 1)

        let secondStart = start.addingTimeInterval(500)
        try state.start(request(), now: secondStart)
        #expect(state.plannedRestIsLong == true)
        #expect(state.plannedRestSeconds == 50)

        state.advance(to: secondStart.addingTimeInterval(100))
        #expect(state.phase == .resting)
        #expect(state.restEndsAt == secondStart.addingTimeInterval(150))
        #expect(state.completedWorks == 2)

        state.advance(to: secondStart.addingTimeInterval(149))
        #expect(state.phase == .resting)
        state.advance(to: secondStart.addingTimeInterval(150))
        #expect(state.phase == .idle)
        #expect(state.completedWorks == 0)
    }

    @Test func missedWorkAndRestDeadlinesCollapseToIdle() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)

        state.advance(to: start.addingTimeInterval(10_000))

        #expect(state.phase == .idle)
        #expect(state.completedWorks == 1, "the first work and its short rest both elapsed")
        #expect(state.workEndsAt == nil)
        #expect(state.restEndsAt == nil)
        #expect(state.blocklist.isEmpty)
    }

    @Test func missedWorkDeadlineLandsInRest() throws {
        var state = SessionState.idle()
        try state.start(request(work: 100, shortRest: 200, longRest: 300, perSet: 2), now: start)

        state.advance(to: start.addingTimeInterval(150))

        #expect(state.phase == .resting)
        #expect(state.restEndsAt == start.addingTimeInterval(300))
        #expect(state.completedWorks == 1)
    }

    @Test func cancelWorkOnlyAffectsWorkingPhase() throws {
        var state = SessionState.idle()
        state.cancelWork()
        #expect(state == SessionState.idle())

        try state.start(request(), now: start)
        state.cancelWork()

        #expect(state.phase == .idle)
        #expect(state.completedWorks == 0)
        #expect(state.workEndsAt == nil)
        #expect(state.plannedRestSeconds == nil)
        #expect(state.blocklist.isEmpty)

        state.cancelWork()
        #expect(state.phase == .idle)
    }

    @Test func cancelDuringRestIsANoOp() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)
        state.advance(to: start.addingTimeInterval(100))
        let resting = state

        state.cancelWork()
        #expect(state == resting)
    }

    @Test func resetRestEndsShortRestKeepingProgress() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)
        state.advance(to: start.addingTimeInterval(100))
        state.advance(to: start.addingTimeInterval(101))

        state.resetRest()

        #expect(state.phase == .idle)
        #expect(state.completedWorks == 1)
        #expect(state.workEndsAt == nil)
        #expect(state.restEndsAt == nil)
        #expect(state.plannedRestSeconds == nil)
        #expect(state.plannedRestIsLong == nil)
        #expect(state.blocklist.isEmpty)
    }

    @Test func resetRestOnLongRestClosesSet() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)
        state.advance(to: start.addingTimeInterval(100))
        state.advance(to: start.addingTimeInterval(120))

        let secondStart = start.addingTimeInterval(500)
        try state.start(request(), now: secondStart)
        state.advance(to: secondStart.addingTimeInterval(100))
        #expect(state.phase == .resting)
        #expect(state.plannedRestIsLong == true)
        #expect(state.completedWorks == 2)

        state.resetRest()

        #expect(state.phase == .idle)
        #expect(state.completedWorks == 0)
        #expect(state.restEndsAt == nil)
        #expect(state.plannedRestIsLong == nil)
    }

    @Test func resetRestIsANoOpOutsideResting() throws {
        var state = SessionState.idle()
        state.resetRest()
        #expect(state == SessionState.idle())

        try state.start(request(), now: start)
        let working = state
        state.resetRest()
        #expect(state == working)
    }

    @Test func sanitizedForLoadingDropsUnsafeDomainsAndStuckPhases() throws {
        var working = SessionState.idle()
        try working.start(request(domains: ["youtube.com"]), now: start)
        working.blocklist = ["youtube.com", "evil.com\n0.0.0.0 bank.com", "bad domain"]
        let cleanedWorking = working.sanitizedForLoading()
        #expect(cleanedWorking.phase == .working)
        #expect(cleanedWorking.blocklist == ["youtube.com"])
        #expect(cleanedWorking.workEndsAt == start.addingTimeInterval(100))

        var stuckWorking = working
        stuckWorking.workEndsAt = nil
        let recoveredFromStuckWork = stuckWorking.sanitizedForLoading()
        #expect(recoveredFromStuckWork.phase == .idle)
        #expect(recoveredFromStuckWork.blocklist.isEmpty)
        #expect(recoveredFromStuckWork.workEndsAt == nil)

        var resting = SessionState.idle()
        try resting.start(request(), now: start)
        resting.advance(to: start.addingTimeInterval(100))
        resting.restEndsAt = nil
        let recoveredFromStuckRest = resting.sanitizedForLoading()
        #expect(recoveredFromStuckRest.phase == .idle)
        #expect(recoveredFromStuckRest.restEndsAt == nil)

        let idleProgress = SessionState(completedWorks: 1, worksPerSet: 2)
        #expect(idleProgress.sanitizedForLoading() == idleProgress)

        let clamped = SessionState(completedWorks: -3, worksPerSet: 0).sanitizedForLoading()
        #expect(clamped.phase == .idle)
        #expect(clamped.completedWorks == 0)
        #expect(clamped.worksPerSet == 1)
    }

    @Test func stateRoundTripsThroughWireCoding() throws {
        var state = SessionState.idle()
        try state.start(request(), now: start)
        let data = try WireCoding.encode(state)
        let decoded = try WireCoding.decode(SessionState.self, from: data)
        #expect(decoded == state)
    }
}
