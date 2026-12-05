import Cocoa

final class StatusBarService: NSObject {
    static let shared = StatusBarService()

    private var statusItem: NSStatusItem?
    private var timer: Timer?
    private var enabledUpcomingEvent = false
    private var selectedCalendarIds: [String]?

    var onOpenBeam: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onReindexFiles: (() -> Void)?
    var onClickUpcomingEvent: (() -> Void)?

    private override init() {
        super.init()
        setupStatusItem()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "sparkle.magnifyingglass", accessibilityDescription: "Beam")
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
        }

        let menu = NSMenu()
        let openItem = NSMenuItem(title: "Open Beam", action: #selector(handleOpen), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(handleSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let reindexItem = NSMenuItem(title: "Re-index Files", action: #selector(handleReindex), keyEquivalent: "")
        reindexItem.target = self
        menu.addItem(reindexItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Beam", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    func updateUpcomingEventMonitor(enabled: Bool, selectedCalendarIds: [String]?) {
        self.enabledUpcomingEvent = enabled
        self.selectedCalendarIds = selectedCalendarIds
        timer?.invalidate()
        timer = nil

        if !enabled {
            DispatchQueue.main.async {
                self.statusItem?.button?.title = ""
            }
            return
        }

        refreshTitle()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshTitle()
        }
    }

    func refreshTitle() {
        guard enabledUpcomingEvent else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            guard CalendarService.shared.authorizationStatusString == "authorized" else {
                DispatchQueue.main.async { self.statusItem?.button?.title = "" }
                return
            }

            let events = CalendarService.shared.getEvents(selectedCalendarIds: self.selectedCalendarIds)
            let now = Date()
            let cal = Calendar.current

            let upcoming = events.first { ev in
                if ev.isAllDay || ev.isDeclined || ev.status == 3 { return false }
                if now >= ev.startDate && now <= ev.endDate { return true }
                return ev.startDate >= now && cal.isDateInToday(ev.startDate)
            }

            DispatchQueue.main.async {
                guard let ev = upcoming else {
                    self.statusItem?.button?.title = ""
                    return
                }
                let raw = ev.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = raw.count > 18 ? String(raw.prefix(18)) + "…" : raw
                let mins = ev.startDate.timeIntervalSince(now) / 60
                if mins <= 0 {
                    self.statusItem?.button?.title = " \(title)"
                } else {
                    let h = Int(mins) / 60
                    let m = Int(mins) % 60
                    let hStr = h > 0 ? "\(h)h " : ""
                    self.statusItem?.button?.title = " \(title) • \(hStr)\(m)m"
                }
            }
        }
    }

    @objc private func handleOpen() { onOpenBeam?() }
    @objc private func handleSettings() { onOpenSettings?() }
    @objc private func handleReindex() { onReindexFiles?() }
    @objc private func handleQuit() { NSApplication.shared.terminate(nil) }
}
