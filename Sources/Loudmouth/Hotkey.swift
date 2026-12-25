import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A keyboard shortcut that works in every app. macOS watches the keys, so no permission is needed.
final class Hotkey {
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            Unmanaged<Hotkey>.fromOpaque(context!).takeUnretainedValue().action()
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func set(_ shortcut: Shortcut?) {
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        guard let shortcut else { return }
        let id = EventHotKeyID(signature: 0x4C4F_5544, id: 1)
        RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &registered)
    }
}

extension Shortcut {
    /// Nil unless Control, Option or Command is held with a letter, digit or function key.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.control, .option, .command]),
              let key = event.charactersIgnoringModifiers?.uppercased(), let first = key.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first) else { return nil }
        var modifiers = 0
        var text = ""
        for (flag, code, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")]
        where flags.contains(flag) {
            modifiers |= code
            text += symbol
        }
        self.init(key: UInt32(event.keyCode), modifiers: UInt32(modifiers), text: text + key)
    }
}

struct ShortcutField: View {
    let shortcut: Shortcut?
    let set: (Shortcut?) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? record() : stop() } label: {
            Text(monitor != nil ? "Type a shortcut" : shortcut?.text ?? "Record shortcut")
                .padding(.horizontal, 10).frame(minWidth: 152, alignment: .leading).frame(height: 28)
        }
        .buttonStyle(QuietButton(filled: true))
        .accessibilityLabel("Shortcut to open the panel, \(shortcut?.text ?? "none")")
        .onDisappear(perform: stop)
        if shortcut != nil, monitor == nil { TextButton("Clear") { set(nil) } }
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
            } else if let new = Shortcut(event) {
                set(new)
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
