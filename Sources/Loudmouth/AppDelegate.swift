import AppKit
import LoudmouthEngine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = Model(store: SavedStore(.standard))
    private var crashGuard = CrashGuard(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Loudmouth"))
    private var item: NSStatusItem!
    private var panel: Panel?
    private var closedAt = Date.distantPast
    private var settings: NSWindow?
    private var hotkey: Hotkey?
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.isOn = true
        let launch = crashGuard.begin()
        Log.write("Loudmouth started\(launch == .normal ? "" : ", \(launch)")")

        NSApp.mainMenu = makeMainMenu()
        Self.placeMenuBarIcon()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = Self.iconName
        item.button?.image = Logo.menuBarImage
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        hotkey = Hotkey { [weak self] in self?.togglePanel() }
        follow()
        // A signal must also leave the sound as it was and count as a proper quit.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
        model.start(safeMode: launch == .safeMode)
        model.updates.start()
        // For Scripts/ci-update.sh, which cannot press the button.
        if CommandLine.arguments.contains("--update") { model.updates.install() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        let answered = model.stop()
        crashGuard.end()
        Log.write("Loudmouth quit\(answered ? "" : ", Core Audio did not answer")")
        Log.finish()
    }

    /// Opening the app again from Finder shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if panel?.isVisible != true { openPanel() }
        return false
    }

    private static let iconName = "Loudmouth"

    /// macOS puts new icons at the far left, where a notch or a long menu can hide them. This asks for
    /// a place near the right once. After that the place is the user's, who can drag it with Command.
    /// The key is not documented, so a macOS that ignores it only shows the icon where it would anyway.
    private static func placeMenuBarIcon() {
        let key = "NSStatusItem Preferred Position "
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key + iconName) == nil else { return }
        defaults.set(defaults.object(forKey: key + "Item-0") ?? 250, forKey: key + iconName)
    }

    /// Applies the appearance and the shortcut now and after each change.
    private func follow() {
        withObservationTracking {
            let appearance = model.saved.appearance
            NSApp.appearance = switch appearance {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
            if shortcut != model.saved.shortcut {
                shortcut = model.saved.shortcut
                hotkey?.set(shortcut)
            }
        } onChange: { [weak self] in DispatchQueue.main.async { self?.follow() } }
    }
    private var shortcut: Shortcut?

    // MARK: - Menu bar

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePanel()
        }
    }

    private func showMenu() {
        closePanel()
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Loudmouth", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Never seen, because the app has no menu bar of its own. macOS looks up Command-Q and the
    /// text editing shortcuts here.
    private func makeMainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        app.addItem(withTitle: "Quit Loudmouth", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let menu = NSMenu()
        for part in [app, edit] { menu.addItem(withTitle: part.title, action: nil, keyEquivalent: "").submenu = part }
        return menu
    }

    // MARK: - Panel

    private func togglePanel() {
        // The click that closes the panel by taking its focus must not open it again.
        if panel?.isVisible == true { closePanel() } else if closedAt.timeIntervalSinceNow < -0.2 { openPanel() }
    }

    private func openPanel() {
        let panel = panel ?? makePanel()
        self.panel = panel
        model.panelOpened()
        place(panel)
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
    }

    private func closePanel() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        closedAt = Date()
        item.button?.highlight(false)
        model.panelClosed()
    }

    private func makePanel() -> Panel {
        let panel = Panel(model: model) { [weak self] in self?.openSettings() }
        panel.delegate = self
        panel.onClose = { [weak self] in self?.closePanel() }
        return panel
    }

    private func place(_ panel: NSPanel) {
        guard let button = item.button, let window = button.window else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let width = panel.frame.width
        let x = min(max(icon.midX - width / 2, screen.minX + 8), screen.maxX - width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: icon.minY - 6))
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { closePanel() }
    }

    // MARK: - Settings

    @objc private func openSettings() {
        closePanel()
        model.refresh()
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }
}
