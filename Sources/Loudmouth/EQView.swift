import SwiftUI

/// The ten bands of one app, under its row.
struct EQView: View {
    let model: Model
    let row: Model.Row

    private enum Naming { case new, rename }
    @State private var naming: Naming?
    @State private var draft = ""
    @State private var touched: Int?
    @FocusState private var typing: Bool
    @Environment(\.palette) private var palette

    private static let feet = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private static let names = ["32 Hz", "64 Hz", "125 Hz", "250 Hz", "500 Hz", "1 kHz", "2 kHz", "4 kHz", "8 kHz", "16 kHz"]
    private var preset: String { row.saved.preset }
    private var presets: Presets { model.saved.presets }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Toggle("EQ", isOn: Binding { row.saved.eqOn } set: { on in model.edit(row) { $0.eqOn = on } })
                    .toggleStyle(.checkbox)
                if let naming { nameField(naming) } else { presetLine }
            }
            .font(.system(size: 13))
            .frame(height: 28)
            sliders.padding(.top, 12)
            HStack(spacing: 0) {
                ForEach(0..<10, id: \.self) { i in
                    Text(touched == i ? decibels(bands[i]) : Self.feet[i]).frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(palette.dim)
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
        .padding(EdgeInsets(top: 10, leading: Column.icon + Column.gap, bottom: 14, trailing: 0))
    }

    private var bands: [Float] { model.bands(of: row) }

    private func decibels(_ value: Float) -> String {
        (value > 0 ? "+" : "") + (value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value))
    }

    // MARK: - Presets

    @ViewBuilder private var presetLine: some View {
        PopUp(filled: true, accessibilityLabel: "Preset, \(preset)", choices: {
            presets.all.map { item in Choice(title: item.name, selected: item.name == preset) { model.choosePreset(item.name, for: row) } }
        }) { PopUpLabel(text: preset) }
            .frame(width: 170)
        if row.saved.bands != nil { Text("Edited").foregroundStyle(palette.dim) }
        Spacer(minLength: 0)
        HStack(spacing: 0) {
            if row.saved.bands != nil {
                TextButton("Save") { model.savePreset(preset, for: row) }
                TextButton("Save as new") { begin(.new, presets.suggestion(for: preset)) }
                TextButton("Undo") { model.edit(row) { $0.bands = nil } }
            } else if presets.isEdited(preset) {
                TextButton("Restore original") { model.restorePreset(preset) }
            } else if !presets.isBuiltIn(preset) {
                TextButton("Rename") { begin(.rename, preset) }
                TextButton("Delete") { model.deletePreset(preset) }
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
                                .offset(y: -CGFloat(bands[i]) / 12 * space.size.height * 0.46)
                        }
                        .frame(maxWidth: .infinity)
                        .modifier(BandKeys(name: Self.names[i], value: decibels(bands[i]) + " dB") { model.setBand(i, bands[i] + $0, of: row) })
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let i = min(max(Int(drag.location.x / space.size.width * 10), 0), 9)
                    let value = Float((0.5 - drag.location.y / space.size.height) / 0.46 * 12)
                    touched = i
                    model.setBand(i, abs(value) < 0.7 ? 0 : value, of: row)
                }
                .onEnded { _ in touched = nil })
        }
        .frame(height: 112)
        .opacity(row.saved.eqOn ? 1 : 0.45)
    }
}

/// Keyboard and VoiceOver for one band.
private struct BandKeys: ViewModifier {
    let name: String
    let value: String
    let change: (Float) -> Void
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .overlay { if focused { RoundedRectangle(cornerRadius: 4).stroke(palette.ink, lineWidth: 2) } }
            .onKeyPress(.upArrow) { change(0.5); return .handled }
            .onKeyPress(.downArrow) { change(-0.5); return .handled }
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { change($0 == .increment ? 0.5 : -0.5) }
    }
}
