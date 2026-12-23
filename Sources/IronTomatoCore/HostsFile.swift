import Foundation
import Darwin

public enum HostsError: Error, LocalizedError, Equatable {
    case readFailed(String)
    case writeFailed(String)
    case backupFailed(String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let reason):
            return "не удалось прочитать /etc/hosts (\(reason))"
        case .writeFailed(let reason):
            return "не удалось записать /etc/hosts (\(reason))"
        case .backupFailed(let reason):
            return "не удалось сохранить резервную копию /etc/hosts (\(reason))"
        }
    }
}

/// Pure text transformation of the hosts file. Only complete sections between our
/// markers are touched; everything outside them, including malformed lookalikes, is kept.
public enum HostsDocument {
    public static let beginMarker = "# >>> IronTomato managed block >>>"
    public static let endMarker = "# <<< IronTomato managed block <<<"

    public static func sectionLines(for domains: [String]) -> [String] {
        let entries = DomainNormalizer.hostsEntries(for: domains)
        guard !entries.isEmpty else { return [] }
        return [beginMarker] + entries + [endMarker]
    }

    public static func replacingBlock(in content: String, domains: [String]) -> String {
        let lines = content.components(separatedBy: "\n")
        var kept: [String] = []
        var removedSection = false
        var index = 0
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed == beginMarker,
               let endIndex = lines[(index + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == endMarker }) {
                index = endIndex + 1
                removedSection = true
                continue
            }
            kept.append(lines[index])
            index += 1
        }

        let section = sectionLines(for: domains)
        if section.isEmpty {
            if !removedSection { return content }
            while let last = kept.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                kept.removeLast()
            }
            return kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n"
        }

        while let last = kept.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            kept.removeLast()
        }
        let head = kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n\n"
        return head + section.joined(separator: "\n") + "\n"
    }
}

public final class HostsManager {
    public let fileURL: URL
    private let backupURL: URL?
    private let flushDNS: () -> Void

    /// `fileURL` must already be resolved (no symlinks); `/etc` is a symlink on macOS.
    public init(
        fileURL: URL = URL(fileURLWithPath: "/etc/hosts").resolvingSymlinksInPath(),
        backupURL: URL? = nil,
        flushDNS: @escaping () -> Void = HostsManager.systemFlushDNS
    ) {
        self.fileURL = fileURL
        self.backupURL = backupURL
        self.flushDNS = flushDNS
    }

    /// Makes the managed section match `domains`. Returns true when the file changed.
    @discardableResult
    public func sync(domains: [String]) throws -> Bool {
        let current: String
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                current = try String(contentsOf: fileURL, encoding: .utf8)
            } catch {
                throw HostsError.readFailed(error.localizedDescription)
            }
        } else {
            current = ""
        }

        let updated = HostsDocument.replacingBlock(in: current, domains: domains)
        guard updated != current else { return false }

        if let backupURL, !FileManager.default.fileExists(atPath: backupURL.path) {
            do {
                try Data(current.utf8).write(to: backupURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
            } catch {
                throw HostsError.backupFailed(error.localizedDescription)
            }
        }

        try Self.writeAtomically(updated, to: fileURL)
        flushDNS()
        return true
    }

    private static func writeAtomically(_ content: String, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        let tempPath = directory.path + "/." + url.lastPathComponent + ".irontomato-" + UUID().uuidString
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let permissions = (attributes?[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644
        let ownerID = (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value
        let groupID = (attributes?[.groupOwnerAccountID] as? NSNumber)?.uint32Value

        let fd = Darwin.open(tempPath, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else {
            throw HostsError.writeFailed(String(cString: strerror(errno)))
        }

        var isClosed = false
        var isRenamed = false
        defer {
            if !isClosed { _ = Darwin.close(fd) }
            if !isRenamed { _ = Darwin.unlink(tempPath) }
        }

        let data = Data(content.utf8)
        func fail(_ reason: String) -> HostsError {
            .writeFailed(reason)
        }

        var written = 0
        while written < data.count {
            let result = data.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                return Darwin.write(fd, base.advanced(by: written), data.count - written)
            }
            if result < 0 {
                if errno == EINTR { continue }
                throw fail(String(cString: strerror(errno)))
            }
            if result == 0 {
                throw fail("write returned 0 bytes")
            }
            written += result
        }

        if let ownerID, let groupID {
            _ = Darwin.fchown(fd, ownerID, groupID)
        }
        if Darwin.fchmod(fd, mode_t(permissions)) != 0 {
            throw fail(String(cString: strerror(errno)))
        }
        if Darwin.fsync(fd) != 0 {
            throw fail(String(cString: strerror(errno)))
        }
        if Darwin.close(fd) != 0 {
            isClosed = true
            throw fail(String(cString: strerror(errno)))
        }
        isClosed = true
        if Darwin.rename(tempPath, url.path) != 0 {
            throw fail(String(cString: strerror(errno)))
        }
        isRenamed = true
    }

    public static func systemFlushDNS() {
        run("/usr/bin/dscacheutil", ["-flushcache"])
        run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
    }

    private static func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // DNS cache flush is best-effort; the hosts entry is already written.
        }
    }
}
