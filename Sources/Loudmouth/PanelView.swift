import LoudmouthEngine
import SwiftUI

/// The widths every row shares, so the columns line up.
enum Column {
    static let panel: CGFloat = 680
    static let icon: CGFloat = 24
    static let name: CGFloat = 132
    static let button: CGFloat = 28
    static let value: CGFloat = 44
    static let choice: CGFloat = 156
    static let gap: CGFloat = 8
}

struct PanelView: View {
    let model: Model
    let openSettings: () -> Void

    var body: some View {
        Themed { PanelContent(model: model, openSettings: openSettings) }
            .frame(width: Column.panel)
            .fixedSize(horizontal: false, vertical: true)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct PanelContent: View {
    let model: Model
    let openSettings: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Messages(model: model)
            SystemRows(model: model).padding(.vertical, 8)
            line
            let groups = model.groups
            if groups.isEmpty {
                Text("No apps are playing audio.").foregroundStyle(palette.dim).padding(.vertical, 18)
                line
            } else if model.rows.count > 8 {
                ScrollView { list(groups) }.frame(height: 400)
            } else {
                list(groups)
            }
            HStack {
                LogoView(shape: Logo.lockup, size: Logo.lockupSize, height: 14).foregroundStyle(palette.fill)
                Spacer()
                TextButton("Settings", action: openSettings).padding(.trailing, -8)
            }
            .frame(height: 40)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var line: some View { palette.line.frame(height: 1) }

    private func list(_ groups: [Model.Group]) -> some View {
        VStack(spacing: 0) {
            ForEach(groups) { group in
                VStack(spacing: 0) {
                    if group.id != model.state.output { DeviceHeading(model: model, device: group.device) }
                    ForEach(group.rows) { AppRow(model: model, row: $0) }
                }
                .padding(.vertical, 8)
                line
            }
        }
    }
}

/// Things worth a sentence: permission, a crash, Core Audio not answering.
private struct Messages: View {
    let model: Model
    @Environment(\.palette) private var palette

    var body: some View {
        if model.safeMode {
            message("Loudmouth quit unexpectedly twice, so it is leaving your sound alone.", "Turn on") { model.startProcessing() }
        }
        if model.notAnswering {
            message("macOS audio is not answering. Your apps keep their normal sound if you quit Loudmouth.", nil) {}
        }
        switch model.access {
        case .allowed: EmptyView()
        case .unknown:
            message("When you first change an app, macOS asks to record system audio. Loudmouth needs that to change the sound. It saves nothing.", nil) {}
        case .waiting:
            message("macOS is asking for permission to record system audio. Loudmouth needs it to change an app's sound. It saves nothing.", nil) {}
        case .blocked:
            message("Loudmouth cannot hear your apps yet. If macOS is asking, choose Allow. If not, turn Loudmouth on under System Audio Recording.", "Open System Settings") {
                SystemSettings.openAudioAccess()
            }
        }
    }

    private func message(_ text: String, _ button: String?, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let button { TextButton(button, filled: true, action: action) }
            }
            .padding(.vertical, 10)
            palette.line.frame(height: 1)
        }
    }
}

private struct SystemRows: View {
    let model: Model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let output = model.output {
                DeviceRow(name: "Output", icon: "hifispeaker", device: output, devices: model.state.outputs,
                          setVolume: { model.setVolume($0, of: output, .output) },
                          toggleMute: { model.setMuted(!(output.muted ?? false), of: output, .output) },
                          choose: { model.choose($0, for: .output) })
                if let notice = model.notice {
                    Text(notice).font(.system(size: 13)).foregroundStyle(palette.dim).padding(.bottom, 8)
                }
            }
            if let input = model.input {
                DeviceRow(name: "Input", icon: "mic", device: input, devices: model.state.inputs, microphone: true,
                          setVolume: { model.setVolume($0, of: input, .input) },
                          toggleMute: { model.setMuted(!(input.muted ?? false), of: input, .input) },
                          choose: { model.choose($0, for: .input) })
            }
            effects
        }
    }

    private var effects: some View {
        let volume = model.alertVolume ?? 1
        let follows = model.effectsFollowOutput
        return RowLayout(icon: Image(systemName: "bell"), name: "Sound Effects") {
            MuteButton(name: "Sound Effects", muted: model.alertsMuted) { model.toggleAlerts() }
        } slider: {
            LevelSlider(position: Double(volume), active: !model.alertsMuted, label: "Sound Effects volume", value: VolumeScale.text(Double(volume))) {
                model.setAlertVolume(Float($0), done: $1)
            }
            .disabled(model.alertVolume == nil)
        } value: {
            Text(model.alertsMuted ? "Muted" : model.alertVolume == nil ? "" : VolumeScale.text(Double(volume)))
        } end: {
            DeviceChoice(label: "Sound Effects device", current: follows ? "Same as Output" : model.effectsDevice?.name ?? "",
                         alone: model.state.outputs.count < 2) {
                [Choice(title: "Same as Output", selected: follows) { if let output = model.state.output { model.choose(output, for: .effects) } }]
                    + model.state.outputs.filter { $0.id != model.state.output }.map { device in
                        Choice(title: device.name, detail: device.kind, selected: device.id == model.state.effects) { model.choose(device.id, for: .effects) }
                    }
            }
        }
    }
}

/// The columns of a row. The last one spans the choice and the button beside it.
private struct RowLayout<Mute: View, Level: View, Value: View, End: View>: View {
    let icon: Image
    let name: String
    @ViewBuilder let mute: Mute
    @ViewBuilder let slider: Level
    @ViewBuilder let value: Value
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: Column.gap) {
            icon.font(.system(size: 16)).frame(width: Column.icon).accessibilityHidden(true)
            Text(name).lineLimit(1).frame(width: Column.name, alignment: .leading)
            mute.frame(width: Column.button)
            slider
            value.font(.system(size: 13)).monospacedDigit().lineLimit(1).frame(width: Column.value, alignment: .trailing)
            end.frame(width: Column.choice + Column.gap + Column.button, alignment: .leading)
        }
        .frame(height: 36)
    }
}

private struct DeviceRow: View {
    let name: String
    let icon: String
    let device: SoundState.Device
    let devices: [SoundState.Device]
    var microphone = false
    let setVolume: (Float) -> Void
    let toggleMute: () -> Void
    let choose: (String) -> Void

    var body: some View {
        let volume = Double(device.volume ?? 1)
        let muted = device.muted ?? false
        RowLayout(icon: Image(systemName: icon), name: name) {
            MuteButton(name: name, muted: muted, microphone: microphone, action: toggleMute).disabled(device.muted == nil)
        } slider: {
            LevelSlider(position: volume, active: !muted, label: name + " volume", value: muted ? "Muted" : VolumeScale.text(volume)) { position, _ in
                setVolume(Float(position))
            }
            .disabled(device.volume == nil)
            .help(device.volume == nil ? "\(device.name) sets its volume itself." : "")
        } value: {
            Text(muted ? "Muted" : device.volume == nil ? "" : VolumeScale.text(volume))
        } end: {
            DeviceChoice(label: name + " device", current: device.name, alone: devices.count < 2) {
                devices.map { item in Choice(title: item.name, detail: item.kind, selected: item.id == device.id) { choose(item.id) } }
            }
        }
    }
}

/// A pop-up, or plain text when there is nothing to choose from.
private struct DeviceChoice: View {
    let label: String
    let current: String
    let alone: Bool
    let choices: () -> [Choice]
    @Environment(\.palette) private var palette

    var body: some View {
        if alone {
            Text(current).font(.system(size: 13)).foregroundStyle(palette.dim).lineLimit(1).padding(.leading, 8)
        } else {
            PopUp(accessibilityLabel: label + ", " + current, choices: choices) { PopUpLabel(text: current) }
                .help(current)
        }
    }
}

/// The name and volume of a device that some apps were sent to.
private struct DeviceHeading: View {
    let model: Model
    let device: SoundState.Device

    var body: some View {
        let volume = Double(device.volume ?? 1)
        HStack(spacing: Column.gap) {
            Text(device.name).fontWeight(.semibold).lineLimit(1)
                .frame(width: Column.icon + Column.name + Column.button + Column.gap * 2, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            LevelSlider(position: volume, active: device.muted != true, label: device.name + " volume", value: VolumeScale.text(volume)) { position, _ in
                model.setVolume(Float(position), of: device, .output)
            }
            .disabled(device.volume == nil)
            Text(device.volume == nil ? "" : VolumeScale.text(volume)).font(.system(size: 13)).monospacedDigit()
                .frame(width: Column.value, alignment: .trailing)
            Color.clear.frame(width: Column.choice + Column.gap + Column.button, height: 1)
        }
        .frame(height: 32)
    }
}

private struct AppRow: View {
    let model: Model
    let row: Model.Row
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var still

    private var open: Bool { model.editing == row.id }
    private var status: String? {
        if model.suspended[row.id] != nil { return "Not changed" }
        if !row.playing { return "Not playing" }
        return model.limiting.contains(row.id) && !row.saved.muted ? "Limiting" : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Column.gap) {
                Image(nsImage: Icons.icon(row.path)).frame(width: Column.icon).accessibilityHidden(true)
                name.frame(width: Column.name, alignment: .leading)
                MuteButton(name: row.name, muted: row.saved.muted) { model.edit(row) { $0.muted.toggle() } }
                slider
                Text(row.saved.muted ? "Muted" : VolumeScale.text(volume)).font(.system(size: 13)).monospacedDigit().lineLimit(1)
                    .frame(width: Column.value, alignment: .trailing)
                equalizer
                if model.state.outputs.count > 1 { route }
            }
            .frame(height: 36)
            if let reason = model.suspended[row.id] {
                HStack(spacing: 8) {
                    Text(reason).font(.system(size: 13)).foregroundStyle(palette.dim)
                    TextButton("Try again") { model.retry(row.id) }
                }
                .padding(.leading, Column.icon + Column.gap)
            }
            if open { EQView(model: model, row: row).transition(.opacity) }
        }
    }

    private var volume: Double { Double(min(row.saved.volume, model.saved.maximumBoost)) }

    /// The status goes beside the name, or under it when the name is long.
    private var name: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.name).fixedSize()
                if let status { statusText(status).fixedSize() }
            }
            VStack(alignment: .leading, spacing: -1) {
                Text(row.name).lineLimit(1).help(row.name)
                if let status { statusText(status) }
            }
        }
    }

    private func statusText(_ text: String) -> some View { Text(text).font(.system(size: 12)).foregroundStyle(palette.dim) }

    private var slider: some View {
        let scale = VolumeScale(maximum: Double(model.saved.maximumBoost))
        return LevelSlider(position: scale.position(of: volume), tick: VolumeScale.full, active: row.playing && !row.saved.muted,
                           label: row.name + " volume", value: row.saved.muted ? "Muted" : VolumeScale.text(volume)) { position, _ in
            model.edit(row) {
                $0.volume = Float(scale.volume(at: position))
                $0.muted = false
            }
        }
    }

    private var equalizer: some View {
        let text = !row.saved.eqOn ? "Off" : row.saved.bands != nil ? "Edited" : row.saved.preset
        let width = model.state.outputs.count > 1 ? Column.choice : Column.choice + Column.gap + Column.button
        return Button {
            withAnimation(still ? nil : .easeOut(duration: 0.15)) { model.editing = open ? nil : row.id }
        } label: {
            PopUpLabel(text: text, up: open)
        }
        .buttonStyle(QuietButton(filled: open))
        .frame(width: width)
        .help("EQ")
        .accessibilityLabel("EQ for \(row.name), \(text)")
    }

    private var route: some View {
        let own = row.saved.device
        return PopUp(accessibilityLabel: "Output device for \(row.name)", choices: {
            [Choice(title: "Same as Output", selected: own == nil) { model.edit(row) { $0.device = nil } }]
                + model.state.outputs.map { device in
                    Choice(title: device.name, detail: device.kind, selected: device.id == own) { model.edit(row) { $0.device = device.id } }
                }
        }) {
            Image(systemName: "arrow.right.to.line").font(.system(size: 12)).foregroundStyle(palette.dim)
                .frame(width: Column.button, height: Column.button)
        }
        .help("Play on another device")
    }
}
