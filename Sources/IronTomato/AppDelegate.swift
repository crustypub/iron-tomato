import AppKit
import Combine
import SwiftUI

/// Owns the status item and popover explicitly: `MenuBarExtra` in window mode did not
/// refresh its label width when the countdown text appeared, while `NSStatusItem` does.
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let model = AppModel()
    private var cancellables = Set<AnyCancellable>()
    private var lastTitle = ""
    private var lastIconKey = ""
    private var popoverClosedAt = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            button.setAccessibilityLabel("Iron Tomato")
            button.toolTip = "Iron Tomato"
        }

        popover.behavior = .transient
        popover.delegate = self
        let hosting = NSHostingController(rootView: ContentView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        let preferred = hosting.preferredContentSize
        popover.contentSize = preferred.width > 0 ? preferred : NSSize(width: 340, height: 420)

        model.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
            .store(in: &cancellables)
        // The countdown lives in the status item, not in the popover's observable state.
        Timer.publish(every: 0.25, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.updateStatusItem() }
            .store(in: &cancellables)
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let phase = model.phase

        let iconKey = phase == .resting ? "cup" : "tomato"
        if iconKey != lastIconKey {
            if phase == .resting {
                button.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: model.phaseTitle)
            } else {
                button.image = TomatoIcon.template
            }
            lastIconKey = iconKey
        }

        let text = model.menuBarText
        let title = text.isEmpty ? "" : " " + text
        if title != lastTitle {
            button.title = title
            lastTitle = title
        }

        let t = model.l10n
        let tooltip: String
        switch phase {
        case .working:
            tooltip = t.t(
                "Iron Tomato — work, \(model.countdownText) left",
                "Iron Tomato — работа, осталось \(model.countdownText)"
            )
        case .resting:
            tooltip = t.t(
                "Iron Tomato — \(model.phaseTitle.lowercased()), \(model.countdownText) left",
                "Iron Tomato — \(model.phaseTitle.lowercased()), осталось \(model.countdownText)"
            )
        case .idle:
            tooltip = "Iron Tomato"
        }
        if button.toolTip != tooltip {
            button.toolTip = tooltip
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        // A transient popover closes on mouse-down over our status item before this action
        // fires; ignore that same click so the popover does not immediately reopen.
        if Date().timeIntervalSince(popoverClosedAt) < 0.15 { return }
        showPopover()
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        button.highlight(true)
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
        statusItem?.button?.highlight(false)
    }
}
