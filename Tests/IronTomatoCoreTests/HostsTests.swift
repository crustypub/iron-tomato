import Foundation
import Testing
@testable import IronTomatoCore

@Suite struct HostsDocumentTests {
    private let original = """
    ##
    # Host Database
    ##
    127.0.0.1\tlocalhost
    255.255.255.255\tbroadcasthost
    ::1             localhost
    """

    @Test func roundTripRestoresOriginalContent() {
        let blocked = HostsDocument.replacingBlock(in: original, domains: ["youtube.com", "reddit.com"])
        #expect(blocked.hasPrefix(original))
        #expect(blocked.contains(HostsDocument.beginMarker))
        #expect(blocked.contains("0.0.0.0 youtube.com"))
        #expect(blocked.contains(":: www.reddit.com"))
        #expect(blocked.hasSuffix(HostsDocument.endMarker + "\n"))

        let unblocked = HostsDocument.replacingBlock(in: blocked, domains: [])
        #expect(unblocked == original + "\n")
    }

    @Test func replacingBlockIsIdempotentAndReplacesOldEntries() {
        let first = HostsDocument.replacingBlock(in: original, domains: ["youtube.com"])
        let again = HostsDocument.replacingBlock(in: first, domains: ["youtube.com"])
        #expect(again == first)

        let updated = HostsDocument.replacingBlock(in: first, domains: ["reddit.com"])
        #expect(!updated.contains("youtube.com"))
        #expect(updated.contains("0.0.0.0 reddit.com"))
        #expect(updated.components(separatedBy: HostsDocument.beginMarker).count == 2)
    }

    @Test func removingEmptyBlockLeavesUnrelatedContentUntouched() {
        let content = "127.0.0.1 localhost\n# my comment\n"
        #expect(HostsDocument.replacingBlock(in: content, domains: []) == content)
    }

    @Test func malformedMarkerDoesNotDeleteFollowingUserContent() {
        let content = "127.0.0.1 localhost\n\(HostsDocument.beginMarker)\n10.0.0.1 important.internal\n"
        let updated = HostsDocument.replacingBlock(in: content, domains: ["youtube.com"])
        #expect(updated.contains("10.0.0.1 important.internal"))
        #expect(updated.contains("0.0.0.0 youtube.com"))
        #expect(updated.contains(content))
    }

    @Test func duplicateSectionsAreCollapsed() {
        let blockA = HostsDocument.replacingBlock(in: original, domains: ["youtube.com"])
        let blockB = HostsDocument.replacingBlock(in: original, domains: ["reddit.com"])
        let joined = blockA + "\n" + blockB
        let cleaned = HostsDocument.replacingBlock(in: joined, domains: ["example.com"])
        #expect(cleaned.components(separatedBy: HostsDocument.beginMarker).count == 2)
        #expect(!cleaned.contains("youtube.com"))
        #expect(!cleaned.contains("reddit.com"))
        #expect(cleaned.contains("0.0.0.0 example.com"))
    }
}

@Suite struct HostsManagerTests {
    private struct Fixture {
        let directory: URL
        let hostsURL: URL
        let backupURL: URL
    }

    private let originalText = "127.0.0.1 localhost\n::1 localhost\n"

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IronTomatoHostsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let hostsURL = directory.appendingPathComponent("hosts")
        let backupURL = directory.appendingPathComponent("hosts.backup")
        try Data(originalText.utf8).write(to: hostsURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: hostsURL.path)
        return Fixture(directory: directory, hostsURL: hostsURL, backupURL: backupURL)
    }

    private func cleanup(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.directory)
    }

    @Test func syncWritesBackupPreservesPermissionsAndFlushesOnce() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }

        var flushes = 0
        let manager = HostsManager(fileURL: fixture.hostsURL, backupURL: fixture.backupURL, flushDNS: { flushes += 1 })

        #expect(try manager.sync(domains: []) == false)
        #expect(flushes == 0)

        #expect(try manager.sync(domains: ["youtube.com", "youtube.com"]) == true)
        #expect(flushes == 1)
        let blocked = try String(contentsOf: fixture.hostsURL, encoding: .utf8)
        #expect(blocked.hasPrefix(originalText))
        #expect(blocked.components(separatedBy: "0.0.0.0 youtube.com").count == 2)
        #expect(blocked.components(separatedBy: "0.0.0.0 www.youtube.com").count == 2)
        #expect(try String(contentsOf: fixture.backupURL, encoding: .utf8) == originalText)

        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.hostsURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o640)

        #expect(try manager.sync(domains: ["youtube.com"]) == false)
        #expect(flushes == 1)

        try Data("changed original\n".utf8).write(to: fixture.backupURL)
        #expect(try manager.sync(domains: []) == true)
        #expect(try String(contentsOf: fixture.hostsURL, encoding: .utf8) == originalText)
        #expect(try String(contentsOf: fixture.backupURL, encoding: .utf8) == "changed original\n")
        #expect(flushes == 2)
    }

    @Test func syncCreatesMissingFile() throws {
        let fixture = try makeFixture()
        defer { cleanup(fixture) }
        try FileManager.default.removeItem(at: fixture.hostsURL)

        let manager = HostsManager(fileURL: fixture.hostsURL, backupURL: nil, flushDNS: {})
        #expect(try manager.sync(domains: []) == false)
        #expect(!FileManager.default.fileExists(atPath: fixture.hostsURL.path))

        #expect(try manager.sync(domains: ["youtube.com"]) == true)
        let created = try String(contentsOf: fixture.hostsURL, encoding: .utf8)
        #expect(created.hasPrefix(HostsDocument.beginMarker))
        #expect(created.contains("0.0.0.0 youtube.com"))
    }

    @Test func unwritableDirectorySurfacesWriteErrorWithoutFlushing() throws {
        if geteuid() == 0 { return }
        let fixture = try makeFixture()
        defer { cleanup(fixture) }

        let readOnlyDirectory = fixture.directory.appendingPathComponent("ro", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnlyDirectory, withIntermediateDirectories: true)
        let file = readOnlyDirectory.appendingPathComponent("hosts")
        try Data(originalText.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnlyDirectory.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnlyDirectory.path)
        }

        var flushes = 0
        let manager = HostsManager(fileURL: file, backupURL: nil, flushDNS: { flushes += 1 })
        #expect(throws: HostsError.self) {
            _ = try manager.sync(domains: ["youtube.com"])
        }
        #expect(try String(contentsOf: file, encoding: .utf8) == originalText)
        #expect(flushes == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: readOnlyDirectory.path) == ["hosts"])
    }
}
