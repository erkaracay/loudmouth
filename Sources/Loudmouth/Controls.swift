import AppKit
import SwiftUI

/// The panel's colours, from DESIGN.md.
struct Palette {
    let panel, track, ink, dim, line, fill, onFill, idle: Color

    static let light = Palette(panel: hex(0xEDEDED), track: hex(0xD2D3D5), ink: .black, dim: hex(0x515357), line: hex(0xCBCCCD),
                               fill: .black, onFill: .white, idle: hex(0x8E9094))
    static let dark = Palette(panel: hex(0x1C1D1F), track: hex(0x37393D), ink: hex(0xF4F4F4), dim: hex(0xA9ABB0), line: hex(0x33353A),
                              fill: hex(0xC5FF00), onFill: .black, idle: hex(0x74777D))

    static func of(_ scheme: ColorScheme) -> Palette { scheme == .dark ? dark : light }

    private static func hex(_ value: Int) -> Color {
        Color(.sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.light }

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Puts the palette for the current appearance into the environment.
struct Themed<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: Content

    var body: some View {
        let palette = Palette.of(scheme)
        content
            .environment(\.palette, palette)
            .foregroundStyle(palette.ink)
            .tint(palette.fill)
            .background(palette.panel)
    }
}

/// A thin slider with a rectangular handle.
struct LevelSlider: View {
    /// 0 to 1.
    let position: Double
    /// Where 100% is, when the slider goes further.
    var tick: Double?
    var active = true
    var step = 0.02
    let label: String
    let value: String
    /// The new position, and whether the handle was let go.
    let move: (Double, Bool) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var enabled
    private let handle = CGSize(width: 9, height: 16)

    var body: some View {
        GeometryReader { space in
            let room = max(space.size.width - handle.width, 1)
            let x = min(max(position, 0), 1) * room
            ZStack(alignment: .leading) {
                if let tick {
                    Rectangle().fill(palette.idle).frame(width: 1, height: 14).offset(x: tick * room + handle.width / 2)
                }
                RoundedRectangle(cornerRadius: 1).fill(palette.track).frame(height: 4)
                RoundedRectangle(cornerRadius: 1).fill(active && enabled ? palette.fill : palette.idle)
                    .frame(width: x + handle.width / 2, height: 4)
                RoundedRectangle(cornerRadius: 2).fill(palette.ink).frame(width: handle.width, height: handle.height).offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { move(min(max(($0.location.x - handle.width / 2) / room, 0), 1), false) }
                .onEnded { move(min(max(($0.location.x - handle.width / 2) / room, 0), 1), true) })
        }
        .frame(height: 28)
        .opacity(enabled ? 1 : 0.4)
        .modifier(KeyboardFocus(margin: 4))
        .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in nudge(-step) }
        .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in nudge(step) }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in _ = nudge(direction == .increment ? step : -step) }
    }

    private func nudge(_ by: Double) -> KeyPress.Result {
        guard enabled else { return .ignored }
        move(min(max(position + by, 0), 1), true)
        return .handled
    }
}

/// Lets a control take the keyboard. The frame appears only when the keyboard brought the user here:
/// after a click it would stay behind and say nothing.
struct KeyboardFocus: ViewModifier {
    var margin: CGFloat = 0
    @FocusState private var focused: Bool
    @State private var framed = false
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .overlay { if framed { RoundedRectangle(cornerRadius: 4).stroke(palette.ink, lineWidth: 2).padding(.horizontal, -margin) } }
            .onChange(of: focused) { framed = focused && NSApp.currentEvent?.type == .keyDown }
    }
}

/// A borderless button that shows its shape when the pointer is over it.
struct QuietButton: ButtonStyle {
    var filled = false
    @Environment(\.palette) private var palette
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(filled || hovering || configuration.isPressed ? palette.track : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(RoundedRectangle(cornerRadius: 4))
            .onHover { hovering = $0 }
    }
}

/// On and off, in the shape of the sliders' handles.
struct SwitchStyle: ToggleStyle {
    var showsLabel = true
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(on ? palette.fill : palette.track)
                    .frame(width: 30, height: 16)
                    .overlay(alignment: on ? .trailing : .leading) {
                        RoundedRectangle(cornerRadius: 2).fill(on ? palette.onFill : palette.ink).frame(width: 12, height: 10).padding(.horizontal, 3)
                    }
                if showsLabel { configuration.label }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// Two arrowheads with the logo's saw teeth between them.
struct BoostSymbol: Shape {
    static let size = CGSize(width: 16, height: 16)
    /// In a box of 24 by 24.
    private static let parts: [[(CGFloat, CGFloat)]] = [
        [(2, 8.1), (12, 2.1), (22, 8.1), (22, 15.1), (17, 9.5), (17, 12.1), (12, 6.5), (7, 12.1), (7, 9.5), (2, 15.1)],
        [(2, 18.5), (7, 12.9), (7, 15.5), (12, 9.9), (17, 15.5), (17, 12.9), (22, 18.5), (22, 21.9), (12, 15.9), (2, 21.9)],
    ]

    func path(in area: CGRect) -> Path {
        var path = Path()
        for part in Self.parts {
            path.addLines(part.map { CGPoint(x: area.minX + $0.0 / 24 * area.width, y: area.minY + $0.1 / 24 * area.height) })
            path.closeSubpath()
        }
        return path
    }
}

struct TextButton: View {
    let title: String
    var filled = false
    let action: () -> Void

    init(_ title: String, filled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 13)).lineLimit(1).fixedSize().padding(.horizontal, 8).frame(height: 28) }
            .buttonStyle(QuietButton(filled: filled))
    }
}

struct MuteButton: View {
    let name: String
    let muted: Bool
    var microphone = false
    let action: () -> Void

    var body: some View {
        let label = (muted ? "Unmute " : "Mute ") + name
        Button(action: action) {
            Image(systemName: microphone ? (muted ? "mic.slash" : "mic") : (muted ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(QuietButton())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// One line of a pop-up menu.
struct Choice {
    var title: String
    var detail = ""
    var selected = false
    var action: () -> Void
}

/// A button that opens a system menu under it.
struct PopUp<Label: View>: View {
    var filled = false
    let accessibilityLabel: String
    let choices: () -> [Choice]
    @ViewBuilder let label: Label
    @State private var anchor = MenuAnchor()

    var body: some View {
        Button { anchor.open(choices()) } label: { label }
            .buttonStyle(QuietButton(filled: filled))
            .background(AnchorView(anchor: anchor))
            .accessibilityLabel(accessibilityLabel)
    }
}

final class MenuAnchor: NSObject {
    weak var view: NSView?
    private var choices: [Choice] = []

    func open(_ choices: [Choice]) {
        guard let view else { return }
        self.choices = choices
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (i, choice) in choices.enumerated() {
            let item = NSMenuItem(title: choice.title, action: #selector(pick), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = choice.selected ? .on : .off
            if !choice.detail.isEmpty { item.subtitle = choice.detail }
            menu.addItem(item)
        }
        menu.minimumWidth = view.bounds.width
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4), in: view)
    }

    @objc private func pick(_ item: NSMenuItem) { choices[item.tag].action() }
}

private struct AnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

struct PopUpLabel: View {
    let text: String
    var up = false
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            Image(systemName: up ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(palette.dim)
        }
        .padding(.leading, 8)
        .padding(.trailing, 9)
        .frame(maxWidth: .infinity)
        .frame(height: 28)
    }
}

/// App icons, read from disk once each.
enum Icons {
    private static var known: [String: NSImage] = [:]

    static func icon(_ path: String?) -> NSImage {
        let path = path ?? "/bin/ls"
        if let icon = known[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 24, height: 24)
        known[path] = icon
        return icon
    }
}
