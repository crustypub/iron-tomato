import IronTomatoCore
import SwiftUI

private enum PopoverTab: String, CaseIterable, Identifiable {
    case intervals
    case sites
    case sounds
    case general

    var id: String { rawValue }

    func title(_ l10n: L10n) -> String {
        switch self {
        case .intervals: return l10n.t("Intervals", "Интервалы")
        case .sites: return l10n.t("Sites", "Сайты")
        case .sounds: return l10n.t("Sounds", "Звуки")
        case .general: return l10n.t("General", "Общие")
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var tab: PopoverTab = .intervals

    var body: some View {
        let t = model.l10n
        VStack(spacing: 10) {
            topPanel

            if let error = model.visibleError {
                ErrorBanner(text: error)
            }

            Picker("", selection: $tab) {
                ForEach(PopoverTab.allCases) { item in
                    Text(item.title(t)).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch tab {
                case .intervals:
                    IntervalsView(model: model)
                case .sites:
                    SitesView(model: model)
                case .sounds:
                    SoundsView(model: model)
                case .general:
                    GeneralView(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            footer
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { model.refresh() }
        .alert(t.t("Cancel this work session?", "Прервать работу?"), isPresented: $model.showCancelConfirmation) {
            Button(t.t("Keep working", "Продолжить"), role: .cancel) {}
            Button(t.t("Cancel and unblock", "Прервать и разблокировать"), role: .destructive) {
                model.resetTimer()
            }
        } message: {
            Text(t.t(
                "The timer will stop, sites will be unblocked, and no break will start.",
                "Таймер остановится, сайты разблокируются, перерыв не начнётся."
            ))
        }
    }

    @ViewBuilder
    private var topPanel: some View {
        let t = model.l10n
        if model.phase == .idle {
            VStack(spacing: 6) {
                Button(action: model.startWork) {
                    Text(model.actionInFlight
                         ? t.t("Starting…", "Запуск…")
                         : t.t("Start", "Старт"))
                }
                .buttonStyle(StartButtonStyle())
                .disabled(!model.helperAvailable || model.actionInFlight)

                if !model.helperAvailable {
                    Text(t.t(
                        "Helper is not installed or not responding — see the General tab.",
                        "Помощник не установлен или не отвечает — вкладка «Общие»."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        } else {
            VStack(spacing: 8) {
                // Only the countdown card refreshes on a timer; buttons and form fields
                // outside it keep their identity and keyboard focus.
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    VStack(spacing: 2) {
                        Text(model.phaseTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(model.countdownText)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accentColor.opacity(0.13))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(accentColor.opacity(0.3), lineWidth: 1)
                    )
                }

                if model.phase == .working {
                    Button(t.t("Cancel session", "Отменить сессию")) {
                        model.showCancelConfirmation = true
                    }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.red)
                    .disabled(model.actionInFlight)
                } else if model.phase == .resting {
                    Button(t.t("Reset break", "Сбросить перерыв")) {
                        model.resetTimer()
                    }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(accentColor)
                    .disabled(model.actionInFlight)
                    .help(t.t("End the break and return to idle", "Завершить перерыв и вернуться к ожиданию"))
                }
            }
        }
    }

    private var accentColor: Color {
        model.phase == .working
            ? Color(red: 0.80, green: 0.22, blue: 0.19)
            : Color(red: 0.18, green: 0.52, blue: 0.35)
    }

    private var footer: some View {
        let t = model.l10n
        return VStack(spacing: 6) {
            Divider()
            HStack {
                Button(t.t("About", "О программе")) { model.showAbout() }
                    .buttonStyle(.plain)
                Spacer()
            }
            HStack {
                Button(t.t("Quit", "Выйти")) { model.quit() }
                    .buttonStyle(.plain)
                    .keyboardShortcut("q", modifiers: .command)
                Spacer()
                Text("⌘Q")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13))
    }
}

private struct StartButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.88, green: 0.29, blue: 0.25),
                                Color(red: 0.72, green: 0.16, blue: 0.14),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .opacity(configuration.isPressed ? 0.82 : 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
                    .padding(2)
            )
            .opacity(isEnabled ? 1 : 0.5)
    }
}

private struct ErrorBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(Color.red)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.red.opacity(0.10))
        )
    }
}

private struct IntervalsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.l10n
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                IntervalRow(
                    title: t.t("Work interval", "Рабочий интервал"),
                    value: $model.settings.workMinutes,
                    range: 1...180,
                    unit: t.t("min", "мин"),
                    values: [5, 10, 15, 20, 25, 30, 40, 45, 50, 60, 90],
                    l10n: t
                )
                Divider().opacity(0.5)
                IntervalRow(
                    title: t.t("Short break", "Короткий перерыв"),
                    value: $model.settings.shortRestMinutes,
                    range: 1...120,
                    unit: t.t("min", "мин"),
                    values: [1, 3, 5, 10, 15, 20, 25, 30],
                    l10n: t
                )
                Divider().opacity(0.5)
                IntervalRow(
                    title: t.t("Long break", "Длинный перерыв"),
                    value: $model.settings.longRestMinutes,
                    range: 1...180,
                    unit: t.t("min", "мин"),
                    values: [5, 10, 15, 20, 25, 30, 45, 60, 90],
                    l10n: t
                )
                Divider().opacity(0.5)
                IntervalRow(
                    title: t.t("Work intervals per set", "Рабочих интервалов в сете"),
                    value: $model.settings.worksPerSet,
                    range: 1...12,
                    unit: "",
                    values: [],
                    l10n: t
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .disabled(model.isSessionActive)
            .opacity(model.isSessionActive ? 0.6 : 1)

            Text(model.isSessionActive
                 ? t.t("Settings can be changed after the session ends.", "Настройки можно менять после завершения сессии.")
                 : t.t("After every Nth work interval a long break starts.", "После каждого N-го рабочего интервала будет длинный перерыв."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct IntervalRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    let values: [Int]
    let l10n: L10n

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13))
            Spacer(minLength: 4)
            if !values.isEmpty {
                Picker(title, selection: clampedValue) {
                    ForEach(pickerValues, id: \.self) { minute in
                        Text("\(minute) \(unit)").tag(minute)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 76, alignment: .trailing)
                .accessibilityLabel(l10n.t("\(title): choose from list", "\(title): выбрать из списка"))
                .help(l10n.t("Choose from list", "Выбрать из списка"))
            }
            TextField("", value: clampedValue, format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13).monospacedDigit())
                .frame(width: 40)
                .controlSize(.small)
                .accessibilityLabel(unit.isEmpty ? title : "\(title), \(unit)")
                .help(unit.isEmpty
                      ? l10n.t("Enter manually", "Ввести вручную")
                      : l10n.t("Enter manually, \(unit)", "Ввести вручную, \(unit)"))
            Stepper("", value: clampedValue, in: range)
                .labelsHidden()
                .accessibilityLabel(l10n.t("\(title): adjust", "\(title): изменить"))
        }
        .frame(height: 34)
    }

    /// The select is bound to the same value as manual input, so a manually entered
    /// value that is not in the quick list is added to it and shown as selected.
    private var pickerValues: [Int] {
        Array(Set(values + [value])).sorted()
    }

    private var clampedValue: Binding<Int> {
        Binding(
            get: { value },
            set: { newValue in value = min(max(newValue, range.lowerBound), range.upperBound) }
        )
    }
}

private struct SitesView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.l10n
        let parsed = model.parsedBlocklist
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $model.settings.blocklistText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(height: 148)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .disabled(model.isSessionActive)
                .opacity(model.isSessionActive ? 0.6 : 1)

            if let firstInvalid = parsed.invalid.first {
                Text(invalidSummary(parsed.invalid, first: firstInvalid, t))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if parsed.domains.isEmpty {
                Text(t.t(
                    "One domain per line. An empty list is just a timer without blocking.",
                    "По одному домену в строке. Пустой список — просто таймер без блокировки."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(t.t(
                    "Domains to block: \(parsed.domains.count). The bare domain and www are blocked.",
                    "Доменов к блокировке: \(parsed.domains.count). Блокируются сам домен и www."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.isSessionActive {
                Text(t.t("The list is locked until the session ends.", "Список зафиксирован до конца сессии."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func invalidSummary(_ invalid: [String], first: String, _ l10n: L10n) -> String {
        invalid.count == 1
            ? l10n.t(
                "Not recognized: “\(first)”. Fix or remove the line.",
                "Не распознано: «\(first)». Исправьте или удалите строку."
            )
            : l10n.t(
                "Unrecognized lines: \(invalid.count), first is “\(first)”.",
                "Не распознано строк: \(invalid.count), первая — «\(first)»."
            )
    }
}

private struct SoundsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.l10n
        VStack(alignment: .leading, spacing: 6) {
            Toggle(t.t("Sound when intervals change", "Звук при смене интервалов"), isOn: $model.settings.soundsEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 13))

            Divider().opacity(0.5).padding(.vertical, 4)

            HStack {
                Text(t.t("Sound", "Звук"))
                    .font(.system(size: 13))
                Spacer()
                Picker(t.t("Sound", "Звук"), selection: $model.settings.soundName) {
                    ForEach(PomodoroSettings.availableSounds, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .disabled(!model.settings.soundsEnabled)
            }

            Button(t.t("Preview", "Прослушать")) { model.previewSound() }
                .disabled(!model.settings.soundsEnabled)

            Text(t.t("Sound plays only while the app is running.", "Звук играет, только когда приложение запущено."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}

private struct GeneralView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.l10n
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.helperStatusTitle)
                            .font(.system(size: 13, weight: .medium))
                        Text(model.helperStatusDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if model.helperActionInFlight {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text(t.t("Waiting for confirmation…", "Ожидание подтверждения…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if model.helperAvailable {
                    Button(t.t("Remove helper", "Удалить помощника")) { model.uninstallHelper() }
                        .disabled(model.isSessionActive)
                    if model.isSessionActive {
                        Text(t.t("Removing is available after the session ends.", "Удаление доступно после завершения сессии."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button(model.helperButtonTitle) { model.installHelper() }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(t.t("Language", "Язык"))
                        .font(.system(size: 13))
                    Spacer()
                    Picker(t.t("Language", "Язык"), selection: $model.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 130, alignment: .trailing)
                    .accessibilityLabel(t.t("Language", "Язык"))
                }

                Divider().opacity(0.5)

                Toggle(t.t("Launch at login", "Запускать при входе"), isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 13))

                Text(t.t(
                    "The icon will appear in the menu bar after you log in.",
                    "Иконка появится в строке меню после входа в систему."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
        }
    }

    private var statusColor: Color {
        if model.helperAvailable { return .green }
        return model.helperActionInFlight ? .yellow : .orange
    }
}
