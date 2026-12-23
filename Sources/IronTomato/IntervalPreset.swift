import Foundation

struct IntervalPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let workMinutes: Int
    let shortRestMinutes: Int
    let longRestMinutes: Int
    let worksPerSet: Int

    static let all: [IntervalPreset] = [
        IntervalPreset(id: "standard", name: "Стандарт", workMinutes: 25, shortRestMinutes: 5, longRestMinutes: 15, worksPerSet: 2),
        IntervalPreset(id: "classic", name: "Классика", workMinutes: 25, shortRestMinutes: 5, longRestMinutes: 15, worksPerSet: 4),
        IntervalPreset(id: "sprint", name: "Спринт", workMinutes: 15, shortRestMinutes: 3, longRestMinutes: 10, worksPerSet: 4),
        IntervalPreset(id: "deep", name: "Глубокая работа", workMinutes: 50, shortRestMinutes: 10, longRestMinutes: 20, worksPerSet: 2),
    ]

    static func matching(_ settings: PomodoroSettings) -> IntervalPreset? {
        all.first { $0.matches(settings) }
    }

    func matches(_ settings: PomodoroSettings) -> Bool {
        settings.workMinutes == workMinutes &&
            settings.shortRestMinutes == shortRestMinutes &&
            settings.longRestMinutes == longRestMinutes &&
            settings.worksPerSet == worksPerSet
    }
}
