import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case en
    case ru

    var id: String { rawValue }

    /// Language names are shown in their own language, regardless of the current setting.
    var title: String {
        switch self {
        case .en: return "English"
        case .ru: return "Русский"
        }
    }
}

/// Deliberately tiny: English is the default and comes first at every call site.
struct L10n {
    let language: AppLanguage

    func t(_ en: String, _ ru: String) -> String {
        language == .ru ? ru : en
    }
}
