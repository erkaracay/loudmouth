import SwiftUI

/// The ten bands of one app, under its row.
struct EQView: View {
    let model: Model
    let row: Model.Row

    private enum Naming { case new, rename }
    @State private var naming: Naming?
    @State private var draft = ""
    @FocusState private var typing: Bool
    /// The band whose value is being typed.
    @State private var typed: Int?
    @Environment(\.palette) private var palette

    private static let feet = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private static let names = ["32 Hz", "64 Hz", "125 Hz", "250 Hz", "500 Hz", "1 kHz", "2 kHz", "4 kHz", "8 kHz", "16 kHz"]
    private var preset: String { row.saved.preset }
    private var presets: Presets { model.saved.presets }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Toggle("EQ", isOn: Binding { row.saved.eqOn } set: { on in model.edit(row) { $0.eqOn = on } })
                    .toggleStyle(SwitchStyle())
                if let naming { nameField(naming) } else { presetLine }
            }
            .font(.system(size: 13))
            .frame(height: 28)
            labels("dB") { i in
                BandValue(name: Self.names[i], text: Decibels.text(bands[i]), dim: bands[i] == 0 || !row.saved.eqOn, typing: $typed, band: i) {
                    model.setBand(i, $0, of: row)
                }
            }
            .padding(.top, 10)
            HStack(spacing: 0) {
                scale
                sliders
            }
            .frame(height: Self.height)
            .padding(.vertical, 4)
            labels("Hz") { Text(Self.feet[$0]) }.accessibilityHidden(true)
        }
        .padding(EdgeInsets(top: 6, leading: Column.inset, bottom: 14, trailing: 0))
    }

    private static let height: CGFloat = 112
    /// 12 dB, as a share of the height. The rest is room for the handle.
    private static let reach: CGFloat = 0.46
    private static let scaleWidth: CGFloat = 28

    /// A line of small text with one item per band, and its unit on the left.
    private func labels<Item: View>(_ unit: String, _ item: @escaping (Int) -> Item) -> some View {
        HStack(spacing: 0) {
            Text(unit).frame(width: Self.scaleWidth, alignment: .leading).accessibilityHidden(true)
            ForEach(0..<10, id: \.self) { item($0).frame(maxWidth: .infinity) }
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(palette.dim)
    }

    private var scale: some View {
        ZStack(alignment: .leading) {
            ForEach([12, 0, -12], id: \.self) { value in
                Text(Decibels.text(Float(value))).offset(y: -CGFloat(value) / 12 * Self.height * Self.reach)
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .foregroundStyle(palette.dim)
        .frame(width: Self.scaleWidth, height: Self.height, alignment: .leading)
        .accessibilityHidden(true)
    }

    private var bands: [Float] { model.bands(of: row) }

    // MARK: - Presets

    @ViewBuilder private var presetLine: some View {
        Spacer(minLength: 0)
        HStack(spacing: 0) {
            if row.saved.bands != nil {
                TextButton("Save") { model.savePreset(preset, for: row) }
                TextButton("Save as new") { begin(.new, presets.suggestion(for: preset)) }
                TextButton("Undo") { model.edit(row) { $0.bands = nil } }
            } else if presets.isEdited(preset) {
                TextButton("Restore original") { model.restorePreset(preset) }
            } else if !presets.isBuiltIn(preset) {
                TextButton("Rename preset") { begin(.rename, preset) }
                TextButton("Delete preset") { model.deletePreset(preset) }
            }
        }
        .padding(.trailing, -8)
    }

    private func begin(_ what: Naming, _ name: String) {
        draft = name
        naming = what
        typing = true
    }

    @ViewBuilder private func nameField(_ what: Naming) -> some View {
        let name = draft.trimmingCharacters(in: .whitespaces)
        let unchanged = what == .rename && name == preset
        let free = presets.isFree(name) || (what == .rename && name.caseInsensitiveCompare(preset) == .orderedSame)
        TextField("Preset name", text: $draft)
            .textFieldStyle(.plain)
            .focused($typing)
            .padding(.horizontal, 8)
            .frame(width: 170, height: 28)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.dim))
            .onSubmit { if free || unchanged { commit(what, name) } }
            .onExitCommand { naming = nil }
        TextButton(what == .rename ? "Rename" : "Save", filled: true) { commit(what, name) }.disabled(!free && !unchanged)
        TextButton("Cancel") { naming = nil }
        if !free, !unchanged, !name.isEmpty { Text("That name is taken.").foregroundStyle(palette.dim) }
        Spacer(minLength: 0)
    }

    private func commit(_ what: Naming, _ name: String) {
        naming = nil
        switch what {
        case .new: model.savePreset(name, for: row)
        case .rename: if name != preset { model.renamePreset(preset, to: name) }
        }
    }

    // MARK: - Bands

    private var sliders: some View {
        GeometryReader { space in
            ZStack {
                palette.line.frame(height: 1)
                HStack(spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        ZStack {
                            palette.track.frame(width: 2)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(row.saved.eqOn ? palette.fill : palette.idle)
                                .frame(width: 18, height: 8)
                                .offset(y: -CGFloat(bands[i]) / 12 * space.size.height * Self.reach)
                        }
                        .frame(maxWidth: .infinity)
                        .modifier(BandKeys(name: Self.names[i], value: Decibels.text(bands[i]) + " dB") { model.setBand(i, bands[i] + $0, of: row) })
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let i = min(max(Int(drag.location.x / space.size.width * 10), 0), 9)
                    let value = Float((0.5 - drag.location.y / space.size.height) / Self.reach * 12)
                    model.setBand(i, abs(value) < 0.3 ? 0 : value, of: row)
                })
        }
        .opacity(row.saved.eqOn ? 1 : 0.45)
    }
}

/// Keyboard and VoiceOver for one band. Shift moves in whole decibels.
private struct BandKeys: ViewModifier {
    let name: String
    let value: String
    let change: (Float) -> Void

    func body(content: Content) -> some View {
        content
            .modifier(KeyboardFocus())
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                change((press.key == .upArrow ? 1 : -1) * (press.modifiers.contains(.shift) ? 1 : 0.1))
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { change($0 == .increment ? 0.5 : -0.5) }
    }
}

/// The value of one band. A click lets the user type it, and Tab goes on to the next band.
private struct BandValue: View {
    let name: String
    let text: String
    let dim: Bool
    @Binding var typing: Int?
    let band: Int
    let set: (Float) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        if typing == band {
            TextField(name, text: $draft)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.ink)
                .focused($focused)
                .frame(width: 44, height: 18)
                .background(palette.track, in: RoundedRectangle(cornerRadius: 4))
                .onAppear {
                    draft = text
                    // The field before this one is still giving the keyboard away.
                    DispatchQueue.main.async { focused = true }
                }
                .onSubmit { finish(next: nil) }
                .onKeyPress(keys: [.tab]) { press in
                    let next = band + (press.modifiers.contains(.shift) ? -1 : 1)
                    finish(next: (0..<10).contains(next) ? next : nil)
                    return .handled
                }
                .onExitCommand { typing = nil }
                .onChange(of: focused) { if !focused, typing == band { finish(next: nil) } }
        } else {
            Button { typing = band } label: { Text(text).frame(width: 44, height: 18) }
                .buttonStyle(QuietButton())
                .focusable(false)
                .foregroundStyle(dim ? palette.dim : palette.ink)
                .help("Click to type a value")
                .accessibilityLabel("Type a value for \(name)")
        }
    }

    private func finish(next: Int?) {
        if let value = Decibels.value(draft) { set(value) }
        typing = next
    }
}

/// Levels of the EQ as text.
enum Decibels {
    static func text(_ value: Float) -> String {
        (value > 0 ? "+" : value < 0 ? "\u{2212}" : "") + (value == value.rounded() ? String(Int(abs(value))) : String(format: "%.1f", abs(value)))
    }

    /// Takes a comma as well as a point, and both kinds of minus.
    static func value(_ text: String) -> Float? {
        let plain = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "\u{2212}", with: "-")
            .lowercased().replacingOccurrences(of: "db", with: "").trimmingCharacters(in: .whitespaces)
        guard let value = Float(plain), value.isFinite else { return nil }
        return Model.step(value)
    }
}
