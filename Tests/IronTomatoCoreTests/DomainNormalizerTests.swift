import Testing
@testable import IronTomatoCore

@Suite struct DomainNormalizerTests {
    @Test func normalizesBareDomainsAndURLs() {
        #expect(DomainNormalizer.normalize("YouTube.com") == "youtube.com")
        #expect(DomainNormalizer.normalize("  www.youtube.com  ") == "youtube.com")
        #expect(DomainNormalizer.normalize("https://www.youtube.com/watch?v=1") == "youtube.com")
        #expect(DomainNormalizer.normalize("http://m.youtube.com:8080/feed") == "m.youtube.com")
        #expect(DomainNormalizer.normalize("youtube.com.") == "youtube.com")
        #expect(DomainNormalizer.normalize("news.ycombinator.com") == "news.ycombinator.com")
        #expect(DomainNormalizer.normalize("xn--e1afmkfd.xn--p1ai") == "xn--e1afmkfd.xn--p1ai")
        #expect(DomainNormalizer.normalize("münchen.de") == "xn--mnchen-3ya.de")
    }

    @Test func rejectsInvalidInput() {
        for raw in ["", "   ", "localhost", "127.0.0.1", "1.2.3.4", "example", "foo bar.com", "-bad.com", "bad-.com", "a..com", "example.123", "https://", "www."] {
            #expect(DomainNormalizer.normalize(raw) == nil, "expected nil for \(raw)")
        }
    }

    @Test func parsesLinesAndDeduplicates() {
        let result = DomainNormalizer.parseLines([
            "https://www.reddit.com/r/all",
            "youtube.com",
            "reddit.com",
            "",
            "not a domain",
            "http://youtube.com/feed",
            "m.youtube.com",
        ])
        #expect(result.domains == ["m.youtube.com", "reddit.com", "youtube.com"])
        #expect(result.invalid == ["not a domain"])
    }

    @Test func hostsEntriesCoverBareAndWWWForBothAddressFamilies() {
        let entries = DomainNormalizer.hostsEntries(for: ["youtube.com", "m.youtube.com"])
        #expect(entries == [
            "0.0.0.0 m.youtube.com",
            ":: m.youtube.com",
            "0.0.0.0 www.m.youtube.com",
            ":: www.m.youtube.com",
            "0.0.0.0 www.youtube.com",
            ":: www.youtube.com",
            "0.0.0.0 youtube.com",
            ":: youtube.com",
        ])
    }
}
