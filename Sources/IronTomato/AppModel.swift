import AppKit
import Combine
import Foundation
import IronTomatoCore
import ServiceManagement

struct PomodoroSettings: Codable, Equatable {
    var workMinutes = 25
    var shortRestMinutes = 5
    var longRestMinutes = 15
    var worksPerSet = 2
    var blocklistText = ""
    var soundsEnabled = true
    var soundName = "Glass"

    static let availableSounds = ["Glass", "Ping", "Purr", "Submarine", "Tink", "Funk", "Hero", "Morse", "Sosumi"]

    func clamped() -> PomodoroSettings {
        var copy = self
        copy.workMinutes = min(max(copy.workMinutes, 1), 180)
        copy.shortRestMinutes = min(max(copy.shortRestMinutes, 1), 120)
        copy.longRestMinutes = min(max(copy.longRestMinutes, 1), 180)
        copy.worksPerSet = min(max(copy.worksPerSet, 1), 12)
        if !Self.availableSounds.contains(copy.soundName) {
            copy.soundName = "Glass"
        }
        return copy
    }
}

private struct AdminScriptError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class AppModel: ObservableObject {
    @Published var settings: PomodoroSettings {
        didSet { persistSettings() }
    }
    @Published private(set) var snapshot: HelperReply?
    @Published private(set) var helperAvailable = false
    @Published var localError: String?
    @Published var showCancelConfirmation = false
    @Published private(set) var actionInFlight = false
    @Published private(set) var helperActionInFlight = false
    @Published private(set) var launchAtLogin = false
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }

    private static let settingsKey = "IronTomato.settings.v1"
    private static let languageKey = "IronTomato.language"

    private let backgroundQueue = DispatchQueue(label: "com.irontomato.app.background", qos: .userInitiated)
    private var timer: Timer?
    private var lastRefresh = Date.distantPast
    private var refreshInFlight = false
    private var sound: NSSound?

    init() {
        settings = Self.loadSettings()
        language = Self.loadLanguage()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        refresh()

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Derived view state

    var l10n: L10n { L10n(language: language) }

    var phase: Phase { snapshot?.state.phase ?? .idle }
    var isSessionActive: Bool { phase != .idle }

    var visibleError: String? {
        localError ?? snapshot?.blockingError
    }

    var helperInstalledOnDisk: Bool {
        FileManager.default.fileExists(atPath: HelperConstants.helperPlistPath)
    }

    var helperStatusTitle: String {
        let t = l10n
        if helperAvailable { return t.t("Helper installed", "Помощник установлен") }
        return helperInstalledOnDisk
            ? t.t("Helper is not responding", "Помощник не отвечает")
            : t.t("Helper is not installed", "Помощник не установлен")
    }

    var helperStatusDetail: String {
        let t = l10n
        if helperAvailable {
            return t.t(
                "Blocking keeps running in the background even when the app is closed.",
                "Блокировка работает в фоне, даже если приложение закрыто."
            )
        }
        if helperInstalledOnDisk {
            return t.t("Try reinstalling the helper.", "Попробуйте переустановить помощника.")
        }
        return t.t(
            "You will enter the administrator password once. Without the helper, blocking is unavailable.",
            "Нужен один раз ввести пароль администратора. Без помощника блокировка недоступна."
        )
    }

    var helperButtonTitle: String {
        let t = l10n
        return helperInstalledOnDisk
            ? t.t("Reinstall helper", "Переустановить помощника")
            : t.t("Install helper", "Установить помощника")
    }

    var parsedBlocklist: (domains: [String], invalid: [String]) {
        DomainNormalizer.parseText(settings.blocklistText)
    }

    var phaseTitle: String {
        let t = l10n
        switch phase {
        case .working:
            return t.t("Work", "Работа")
        case .resting:
            return snapshot?.state.plannedRestIsLong == true
                ? t.t("Long break", "Длинный перерыв")
                : t.t("Short break", "Короткий перерыв")
        case .idle:
            return ""
        }
    }

    private var activeDeadline: Date? {
        switch phase {
        case .working:
            return snapshot?.state.workEndsAt
        case .resting:
            return snapshot?.state.restEndsAt
        case .idle:
            return nil
        }
    }

    var remainingSeconds: TimeInterval {
        max(0, activeDeadline?.timeIntervalSinceNow ?? 0)
    }

    var countdownText: String {
        let total = Int(ceil(remainingSeconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var menuBarText: String {
        guard isSessionActive else { return "" }
        return "\(Int(ceil(remainingSeconds / 60)))"
    }

    // MARK: - Polling

    private func tick() {
        // Countdown rendering is driven by TimelineView and the menu bar timer, so polling
        // never publishes clock changes and cannot re-render (or defocus) the whole popover.
        let current = Date()
        let interval: TimeInterval = isSessionActive ? 0.5 : 2.0
        if current.timeIntervalSince(lastRefresh) >= interval {
            refresh()
        }
    }

    func refresh() {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        backgroundQueue.async { [weak self] in
            let result = Result { try HelperClient().fetchState() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshInFlight = false
                // A poll sent before a command can carry an older phase and overwrite the command's reply.
                guard !self.actionInFlight else {
                    self.lastRefresh = Date.distantPast
                    return
                }
                self.lastRefresh = Date()
                switch result {
                case .success(let reply):
                    // @Published fires even when the value is unchanged; keep idle polls silent
                    // so SwiftUI does not rebuild (and defocus) the popover every 2 seconds.
                    if !self.helperAvailable {
                        self.helperAvailable = true
                    }
                    self.apply(reply, clearLocalError: false, playSounds: true)
                case .failure:
                    if self.helperAvailable {
                        self.helperAvailable = false
                    }
                    if self.snapshot != nil {
                        self.snapshot = nil
                    }
                }
            }
        }
    }

    private func apply(_ reply: HelperReply, clearLocalError: Bool, playSounds: Bool) {
        let previousPhase = snapshot?.state.phase
        if snapshot != reply {
            snapshot = reply
        }
        if clearLocalError {
            localError = reply.error
        }
        guard playSounds, previousPhase != reply.state.phase else { return }
        if previousPhase == .working, reply.state.phase != .working {
            playSound()
        } else if previousPhase == .resting, reply.state.phase == .idle {
            playSound()
        }
    }

    // MARK: - Commands

    func startWork() {
        guard !actionInFlight else { return }
        guard helperAvailable, snapshot != nil else {
            localError = l10n.t(
                "Helper is unavailable. Install it in the General tab.",
                "Помощник недоступен. Установите его во вкладке «Общие»."
            )
            return
        }
        let parsed = parsedBlocklist
        guard parsed.invalid.isEmpty else {
            let value = parsed.invalid[0]
            localError = l10n.t(
                "Fix the site list: “\(value)”.",
                "Исправьте список сайтов: «\(value)»."
            )
            return
        }

        localError = nil
        let request = StartRequest(
            workSeconds: Double(settings.workMinutes * 60),
            shortRestSeconds: Double(settings.shortRestMinutes * 60),
            longRestSeconds: Double(settings.longRestMinutes * 60),
            worksPerSet: settings.worksPerSet,
            blocklist: parsed.domains
        )
        actionInFlight = true
        backgroundQueue.async { [weak self] in
            let result = Result { try HelperClient().startWork(request) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.actionInFlight = false
                self.handleActionResult(result)
            }
        }
    }

    /// Cancels work (after UI confirmation) or ends a rest early; the helper decides by phase.
    func resetTimer() {
        guard !actionInFlight else { return }
        localError = nil
        actionInFlight = true
        backgroundQueue.async { [weak self] in
            let result = Result { try HelperClient().cancelWork() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.actionInFlight = false
                self.handleActionResult(result)
            }
        }
    }

    private func handleActionResult(_ result: Result<HelperReply, Error>) {
        lastRefresh = Date()
        switch result {
        case .success(let reply):
            helperAvailable = true
            apply(reply, clearLocalError: true, playSounds: false)
        case .failure:
            helperAvailable = false
            snapshot = nil
            localError = l10n.t(
                "Helper is unavailable. Try reinstalling it in the General tab.",
                "Помощник недоступен. Попробуйте переустановить его во вкладке «Общие»."
            )
        }
    }

    func previewSound() {
        playSound()
    }

    private func playSound() {
        guard settings.soundsEnabled else { return }
        sound?.stop()
        let player = NSSound(named: NSSound.Name(settings.soundName)) ?? NSSound(named: NSSound.Name("Glass"))
        sound = player
        player?.play()
    }

    // MARK: - Helper install / uninstall

    func installHelper() {
        runAdminScript(named: "install-helper.sh")
    }

    func uninstallHelper() {
        guard !isSessionActive else { return }
        runAdminScript(named: "uninstall-helper.sh")
    }

    private func runAdminScript(named name: String) {
        guard !helperActionInFlight else { return }
        guard let scriptURL = Bundle.main.url(forResource: name, withExtension: nil) else {
            localError = l10n.t(
                "Installer script \(name) was not found in the app bundle.",
                "В приложении не найден скрипт \(name)."
            )
            return
        }
        localError = nil
        helperActionInFlight = true
        let language = language
        backgroundQueue.async { [weak self] in
            let result = Self.runAdminScript(at: scriptURL, language: language)
            DispatchQueue.main.async {
                guard let self else { return }
                self.helperActionInFlight = false
                self.lastRefresh = Date.distantPast
                switch result {
                case .success:
                    self.localError = nil
                    self.refresh()
                case .failure(let error):
                    self.localError = error.localizedDescription
                }
            }
        }
    }

    private static func runAdminScript(at url: URL, language: AppLanguage) -> Result<Void, Error> {
        let t = L10n(language: language)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e", "on run argv",
            "-e", "do shell script \"/bin/sh \" & quoted form of (item 1 of argv) with administrator privileges",
            "-e", "end run",
            url.path,
        ]
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        do {
            try process.run()
        } catch {
            return .failure(AdminScriptError(message: t.t(
                "Could not start the installer: \(error.localizedDescription)",
                "Не удалось запустить установщик: \(error.localizedDescription)"
            )))
        }
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return .success(()) }

        let stderr = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stdout = String(data: outputData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if stderr.contains("-128") || stderr.localizedCaseInsensitiveContains("user canceled") || stderr.localizedCaseInsensitiveContains("user cancelled") {
            return .failure(AdminScriptError(message: t.t("Action cancelled.", "Действие отменено.")))
        }
        let detail = stderr.isEmpty ? stdout : stderr
        let exitMessage = t.t(
            "The script exited with code \(process.terminationStatus).",
            "Скрипт завершился с кодом \(process.terminationStatus)."
        )
        return .failure(AdminScriptError(message: detail.isEmpty ? exitMessage : detail))
    }

    // MARK: - Login item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if enabled && !launchAtLogin {
                localError = l10n.t(
                    "macOS did not enable launch at login. Check Login Items in System Settings.",
                    "macOS не включил автозапуск. Проверьте «Объекты входа» в настройках системы."
                )
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            localError = l10n.t(
                "Could not change launch at login: \(error.localizedDescription)",
                "Не удалось изменить автозапуск: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - About / Quit

    func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: l10n.t(
                "A Pomodoro timer with site blocking.\nThe helper runs in the background and survives closing the app.",
                "Помидорный таймер с блокировкой сайтов.\nПомощник работает в фоне и переживает закрытие приложения."
            ),
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Iron Tomato",
            .applicationVersion: HelperConstants.helperVersion,
            .credits: credits,
        ])
    }

    func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings persistence

    private static func loadLanguage() -> AppLanguage {
        guard let raw = UserDefaults.standard.string(forKey: languageKey) else { return .en }
        return AppLanguage(rawValue: raw) ?? .en
    }

    private static func loadSettings() -> PomodoroSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let decoded = try? JSONDecoder().decode(PomodoroSettings.self, from: data) else {
            return PomodoroSettings()
        }
        return decoded.clamped()
    }

    private func persistSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.settingsKey)
    }
}
