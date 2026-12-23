import Foundation

public enum DomainNormalizer {
    /// Accepts a bare domain or a pasted URL and returns the normalized domain
    /// (lowercase, no scheme/path/port, no leading `www.`). Returns nil if it is not a hostname.
    public static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text),
              var host = url.host()?.lowercased() else {
            return nil
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        guard isValid(host) else { return nil }
        return host
    }

    /// Splits user input into valid normalized domains and the lines that could not be parsed.
    public static func parseLines(_ lines: [String]) -> (domains: [String], invalid: [String]) {
        var domains = Set<String>()
        var invalid: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let domain = normalize(trimmed) {
                domains.insert(domain)
            } else {
                invalid.append(trimmed)
            }
        }
        return (domains.sorted(), invalid)
    }

    public static func parseText(_ text: String) -> (domains: [String], invalid: [String]) {
        parseLines(text.components(separatedBy: .newlines))
    }

    /// `hosts` has no wildcard syntax, so a domain is expanded to its bare and `www.` forms.
    public static func hostsEntries(for domains: [String]) -> [String] {
        var names = Set<String>()
        for domain in domains {
            let base = domain.hasPrefix("www.") ? String(domain.dropFirst(4)) : domain
            names.insert(base)
            names.insert("www." + base)
        }
        return names.sorted().flatMap { ["0.0.0.0 \($0)", ":: \($0)"] }
    }

    private static func isValid(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, host.contains(".") else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard let tld = labels.last, tld.count >= 2, tld.contains(where: isLetter) else { return false }
        for label in labels {
            guard (1...63).contains(label.count) else { return false }
            guard label.first != "-", label.last != "-" else { return false }
            guard label.allSatisfy({ isLetter($0) || isDigit($0) || $0 == "-" }) else { return false }
        }
        return true
    }

    private static func isLetter(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 65 && scalar.value <= 90)
    }

    private static func isDigit(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return scalar.value >= 48 && scalar.value <= 57
    }
}
