import Foundation
import Testing
@testable import IronTomatoCore

@Suite struct HelperEngineTests {
    private struct Fixture {
        let root: URL
        let stateDirectory: URL
        let hostsDirectory: URL
        let hostsURL: URL
        let backupURL: URL
    }

    private let originalHosts = "##\n# Host Database\n##\n127.0.0.1\tlocalhost\n255.255.255.255\tbroadcasthost\n::1 localhost\n"
    private let t0 = Date(timeIntervalSince1970: 2_000_000)

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("IronTomatoEngineTests-\(UUID().uuidString)", isDirectory: true)
        let stateDirectory = root.appendingPathComponent("state", isDirectory: true)
        let hostsDirectory = root.appendingPathComponent("etc", isDirectory: true)
        let hostsURL = hostsDirectory.appendingPathComponent("hosts")
        let backupURL = stateDirectory.appendingPathComponent("hosts.backup")
        try FileManager.default.createDirectory(at: hostsDirectory, withIntermediateDirectories: true)
        try Data(originalHosts.utf8).write(to: hostsURL)
        return Fixture(
            root: root,
            stateDirectory: stateDirectory,
            hostsDirectory: hostsDirectory,
            hostsURL: hostsURL,
            backupURL: backupURL
        )
    }

    private func cleanup(_ fixture: Fixture) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.hostsDirectory.path)
        try? FileManager.default.removeItem(at: fixture.root)
    }

    private func makeEngine(_ fixture: Fixture, flush: @escaping () -> Void = {}) -> HelperEngine {
        HelperEngine(
            stateDirectory: fixture.stateDirectory,
            hostsFileURL: fixture.hostsURL,
            backupURL: fixture.backupURL,
            flushDNS: flush
        )
    }

    private func hostsText(_ fixture: Fixture) throws -> String {
        try String(contentsOf: fixture.hostsURL, encoding: .utf8)
    }

    private func startData(work: TimeInterval = 10, shortRest: TimeInterval = 4, longRest: TimeInterval = 7, perSet: Int = 2, domains: [String] = ["YouTube.com", "https://www.reddit.com/r/all"]) throws -> Data {
        try WireCoding.encode(StartRequest(
            workSeconds: work,
            shortRestSeconds: shortRest,
            longRestSeconds: longRest,
            worksPerSet: perSet,
            blocklist: domains
        ))
    }

    @Test func startBlocksCancelUnblocksAndStateIsPersisted() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }

        var flushes = 0
        let engine = makeEngine(fixture, flush: { flushes += 1 })
        engine.bootstrap(now: t0)

        let started = engine.startReply(requestData: try startData(), now: t0)
        #expect(started.error == nil)
        #expect(started.blockingError == nil)
        #expect(started.state.phase == .working)
        #expect(started.state.blocklist == ["reddit.com", "youtube.com"])
        #expect(flushes == 1)

        let blocked = try hostsText(fixture)
        #expect(blocked.hasPrefix(originalHosts))
        #expect(blocked.contains("0.0.0.0 youtube.com"))
        #expect(blocked.contains("0.0.0.0 www.youtube.com"))
        #expect(blocked.contains(":: reddit.com"))
        #expect(try String(contentsOf: fixture.backupURL, encoding: .utf8) == originalHosts)
        #expect(FileManager.default.fileExists(atPath: engine.stateFileURL.path))

        let stillWorking = engine.fetchReply(now: t0.addingTimeInterval(9.9))
        #expect(stillWorking.state.phase == .working)
        #expect(flushes == 1)

        let secondStart = engine.startReply(requestData: try startData(), now: t0.addingTimeInterval(1))
        #expect(secondStart.error != nil)
        #expect(secondStart.state.phase == .working)

        let cancelled = engine.cancelReply(now: t0.addingTimeInterval(2))
        #expect(cancelled.error == nil)
        #expect(cancelled.state.phase == .idle)
        #expect(cancelled.state.completedWorks == 0)
        #expect(flushes == 2)
        #expect(try hostsText(fixture) == originalHosts)

        let secondCancel = engine.cancelReply(now: t0.addingTimeInterval(3))
        #expect(secondCancel.error != nil)
        #expect(secondCancel.state.phase == .idle)
        #expect(flushes == 2)
    }

    @Test func workRestIdleCycleIsAutomaticAndBlocksOnlyDuringWork() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)
        #expect(engine.startReply(requestData: try startData(), now: t0).error == nil)

        engine.tick(now: t0.addingTimeInterval(5))
        #expect(engine.fetchReply(now: t0.addingTimeInterval(5)).state.phase == .working)
        #expect(try hostsText(fixture).contains(HostsDocument.beginMarker))

        engine.tick(now: t0.addingTimeInterval(10))
        let resting = engine.fetchReply(now: t0.addingTimeInterval(10))
        #expect(resting.state.phase == .resting)
        #expect(resting.state.completedWorks == 1)
        #expect(resting.state.restEndsAt == t0.addingTimeInterval(14))
        #expect(try hostsText(fixture) == originalHosts)

        engine.tick(now: t0.addingTimeInterval(13.9))
        #expect(engine.fetchReply(now: t0.addingTimeInterval(13.9)).state.phase == .resting)
        engine.tick(now: t0.addingTimeInterval(14))
        let idle = engine.fetchReply(now: t0.addingTimeInterval(14))
        #expect(idle.state.phase == .idle)
        #expect(idle.state.completedWorks == 1)

        let secondStart = t0.addingTimeInterval(20)
        #expect(engine.startReply(requestData: try startData(), now: secondStart).error == nil)
        let working = engine.fetchReply(now: secondStart)
        #expect(working.state.plannedRestIsLong == true)
        #expect(working.state.plannedRestSeconds == 7)

        engine.tick(now: secondStart.addingTimeInterval(10))
        let longRest = engine.fetchReply(now: secondStart.addingTimeInterval(10))
        #expect(longRest.state.phase == .resting)
        #expect(longRest.state.restEndsAt == secondStart.addingTimeInterval(17))
        #expect(longRest.state.completedWorks == 2)
        #expect(try hostsText(fixture) == originalHosts)

        engine.tick(now: secondStart.addingTimeInterval(17))
        let finished = engine.fetchReply(now: secondStart.addingTimeInterval(17))
        #expect(finished.state.phase == .idle)
        #expect(finished.state.completedWorks == 0)
    }

    @Test func restartDuringWorkReappliesBlockAndKeepsDeadline() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let first = makeEngine(fixture)
        first.bootstrap(now: t0)
        #expect(first.startReply(requestData: try startData(), now: t0).error == nil)

        // Simulate hosts being restored externally and the helper restarting.
        try Data(originalHosts.utf8).write(to: fixture.hostsURL)
        let restarted = makeEngine(fixture)
        restarted.bootstrap(now: t0.addingTimeInterval(3))

        let status = restarted.fetchReply(now: t0.addingTimeInterval(3))
        #expect(status.state.phase == .working)
        #expect(status.state.workEndsAt == t0.addingTimeInterval(10))
        #expect(try hostsText(fixture).contains("0.0.0.0 youtube.com"))

        restarted.tick(now: t0.addingTimeInterval(10))
        #expect(restarted.fetchReply(now: t0.addingTimeInterval(10)).state.phase == .resting)
        #expect(try hostsText(fixture) == originalHosts)
    }

    @Test func rebootAfterDeadlineUnblocksAndGoesIdle() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let first = makeEngine(fixture)
        first.bootstrap(now: t0)
        #expect(first.startReply(requestData: try startData(), now: t0).error == nil)
        #expect(try hostsText(fixture).contains(HostsDocument.beginMarker))

        let afterReboot = makeEngine(fixture)
        afterReboot.bootstrap(now: t0.addingTimeInterval(1000))

        let status = afterReboot.fetchReply(now: t0.addingTimeInterval(1000))
        #expect(status.state.phase == .idle)
        #expect(status.blockingError == nil)
        #expect(try hostsText(fixture) == originalHosts)
    }

    @Test func corruptStateFallsBackToIdleAndRemovesStaleBlock() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let first = makeEngine(fixture)
        first.bootstrap(now: t0)
        #expect(first.startReply(requestData: try startData(), now: t0).error == nil)
        #expect(try hostsText(fixture).contains(HostsDocument.beginMarker))
        try Data("not json".utf8).write(to: first.stateFileURL)

        let recovered = makeEngine(fixture)
        recovered.bootstrap(now: t0.addingTimeInterval(1))

        let status = recovered.fetchReply(now: t0.addingTimeInterval(1))
        #expect(status.state.phase == .idle)
        #expect(status.blockingError == nil)
        #expect(try hostsText(fixture) == originalHosts)
        let files = try FileManager.default.contentsOfDirectory(atPath: fixture.stateDirectory.path)
        #expect(files.contains(where: { $0.hasPrefix("state.corrupt-") }))
    }

    @Test func reconcileRepairsHostsChangedDuringWork() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)
        #expect(engine.startReply(requestData: try startData(), now: t0).error == nil)

        try Data("10.0.0.5 internal\n".utf8).write(to: fixture.hostsURL)
        engine.reconcileHosts()

        let repaired = try hostsText(fixture)
        #expect(repaired.hasPrefix("10.0.0.5 internal\n"))
        #expect(repaired.contains("0.0.0.0 youtube.com"))

        _ = engine.cancelReply(now: t0.addingTimeInterval(1))
        #expect(try hostsText(fixture) == "10.0.0.5 internal\n")
    }

    @Test func hostsFailureIsReportedAndRetriedOnReconcile() throws {
        if geteuid() == 0 { return }
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fixture.hostsDirectory.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.hostsDirectory.path)
        }

        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)
        let started = engine.startReply(requestData: try startData(), now: t0)
        #expect(started.error == nil)
        #expect(started.state.phase == .working)
        #expect(started.blockingError != nil)
        #expect(try hostsText(fixture) == originalHosts)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.hostsDirectory.path)
        engine.reconcileHosts()

        let repaired = engine.fetchReply(now: t0.addingTimeInterval(1))
        #expect(repaired.blockingError == nil)
        #expect(try hostsText(fixture).contains("0.0.0.0 youtube.com"))
    }

    @Test func invalidRequestsAreRejectedWithoutChangingStateOrHosts() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)

        let garbage = engine.startReply(requestData: Data("nope".utf8), now: t0)
        #expect(garbage.error != nil)
        #expect(garbage.state.phase == .idle)
        #expect(try hostsText(fixture) == originalHosts)

        let invalidDomain = engine.startReply(requestData: try startData(domains: ["youtube.com", "bad domain"]), now: t0)
        #expect(invalidDomain.error != nil)
        #expect(invalidDomain.state.phase == .idle)
        #expect(try hostsText(fixture) == originalHosts)

        let badDuration = engine.startReply(requestData: try startData(work: 0), now: t0)
        #expect(badDuration.error != nil)
        #expect(badDuration.state.phase == .idle)
        #expect(try hostsText(fixture) == originalHosts)

        #expect(engine.startReply(requestData: try startData(domains: []), now: t0).error == nil)
        #expect(engine.fetchReply(now: t0).state.phase == .working)
        #expect(try hostsText(fixture) == originalHosts, "empty blocklist is a plain pomodoro timer")
        _ = engine.cancelReply(now: t0.addingTimeInterval(1))
    }

    @Test func stateLoadedFromDiskCannotInjectHostsLines() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        try FileManager.default.createDirectory(at: fixture.stateDirectory, withIntermediateDirectories: true)

        var poisoned = SessionState.idle()
        try poisoned.start(StartRequest(workSeconds: 10, shortRestSeconds: 4, longRestSeconds: 7, worksPerSet: 2, blocklist: ["youtube.com"]), now: t0)
        poisoned.blocklist = ["youtube.com", "evil.com\n0.0.0.0 bank.com", "0.0.0.0 bank.com"]
        try WireCoding.encode(poisoned).write(to: fixture.stateDirectory.appendingPathComponent("state.json"))

        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0.addingTimeInterval(1))

        let reply = engine.fetchReply(now: t0.addingTimeInterval(1))
        #expect(reply.state.phase == .working)
        #expect(reply.state.blocklist == ["youtube.com"])
        let blocked = try hostsText(fixture)
        #expect(blocked.contains("0.0.0.0 youtube.com"))
        #expect(!blocked.contains("bank.com"))
        #expect(!blocked.contains("evil.com"))
        #expect(!blocked.contains("0.0.0.0 0.0.0.0"))

        try Data("{ broken".utf8).write(to: fixture.stateDirectory.appendingPathComponent("state.json"))
        let recovered = makeEngine(fixture)
        recovered.bootstrap(now: t0.addingTimeInterval(2))
        #expect(recovered.fetchReply(now: t0.addingTimeInterval(2)).state.phase == .idle)
        #expect(try hostsText(fixture) == originalHosts)
    }

    @Test func cleanupRemovesBlockAndStateDirectory() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)
        #expect(engine.startReply(requestData: try startData(), now: t0).error == nil)
        #expect(FileManager.default.fileExists(atPath: fixture.stateDirectory.path))

        try engine.cleanup()

        #expect(try hostsText(fixture) == originalHosts)
        #expect(!FileManager.default.fileExists(atPath: fixture.stateDirectory.path))
    }

    @Test func cancelDuringRestEndsItEarlyAndKeepsShortRestProgress() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)
        #expect(engine.startReply(requestData: try startData(work: 10, shortRest: 4, longRest: 7, perSet: 2), now: t0).error == nil)
        engine.tick(now: t0.addingTimeInterval(10))
        #expect(engine.fetchReply(now: t0.addingTimeInterval(10)).state.phase == .resting)

        let reset = engine.cancelReply(now: t0.addingTimeInterval(11))
        #expect(reset.error == nil)
        #expect(reset.state.phase == .idle)
        #expect(reset.state.completedWorks == 1)
        #expect(reset.state.restEndsAt == nil)
        #expect(try hostsText(fixture) == originalHosts)

        // The next work is the second one in the set; its long rest closes the set.
        let secondStart = t0.addingTimeInterval(20)
        #expect(engine.startReply(requestData: try startData(), now: secondStart).error == nil)
        engine.tick(now: secondStart.addingTimeInterval(10))
        let longRest = engine.fetchReply(now: secondStart.addingTimeInterval(10))
        #expect(longRest.state.phase == .resting)
        #expect(longRest.state.plannedRestIsLong == true)
        #expect(longRest.state.completedWorks == 2)

        let skippedLongRest = engine.cancelReply(now: secondStart.addingTimeInterval(11))
        #expect(skippedLongRest.error == nil)
        #expect(skippedLongRest.state.phase == .idle)
        #expect(skippedLongRest.state.completedWorks == 0)
        #expect(try hostsText(fixture) == originalHosts)

        #expect(engine.fetchReply(now: secondStart.addingTimeInterval(12)).state.phase == .idle)
    }

    @Test func cancelWhenIdleReturnsError() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        let engine = makeEngine(fixture)
        engine.bootstrap(now: t0)

        let reply = engine.cancelReply(now: t0)
        #expect(reply.error != nil)
        #expect(reply.state.phase == .idle)
        #expect(try hostsText(fixture) == originalHosts)
    }
}
