import ServiceManagement
import SwiftUI

enum SystemSettings {
    static func openAudioAccess() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
    }
}

struct SettingsView: View {
    let model: Model

    var body: some View {
        Themed { SettingsContent(model: model) }.frame(width: 520).fixedSize(horizontal: false, vertical: true)
    }
}

private struct SettingsContent: View {
    let model: Model
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                line("Appearance") {
                    Segments(label: "Appearance", items: Appearance.allCases, name: \.rawValue, selected: model.saved.appearance) { model.setAppearance($0) }
                }
                line("Open panel") { ShortcutField(shortcut: model.saved.shortcut) { model.setShortcut($0) } }
                line("") {
                    Toggle("Launch at login", isOn: Binding { login } set: { setLogin($0) }).toggleStyle(SwitchStyle())
                }
                if let loginProblem { line("") { note(loginProblem) } }
                if model.updates.isRunning { updates }
            }
            .padding(.vertical, 16)
            rule
            VStack(alignment: .leading, spacing: 8) {
                line("Loudest volume") {
                    Segments(label: "Loudest volume", items: [2, 3, 4], name: { "\(Int($0))x" }, selected: model.saved.maximumBoost) { model.setMaximumBoost($0) }
                }
                line("") { note("Above 100%, a limiter keeps loud peaks from distorting.") }
                line("Audio access") {
                    Text(access).frame(maxWidth: .infinity, alignment: .leading)
                    TextButton("Open System Settings", filled: true) { SystemSettings.openAudioAccess() }
                }
            }
            .padding(.vertical, 16)
            rule
            apps.padding(.vertical, 12)
            rule
            footer
        }
        .font(.system(size: 13))
        .padding(.horizontal, 24)
    }

    @ViewBuilder private var updates: some View {
        let updates = model.updates
        line("Updates") {
            Toggle("Check once a day", isOn: Binding { updates.checksDaily } set: { updates.setChecksDaily($0) }).toggleStyle(SwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            if updates.found != nil {
                TextButton("Update", filled: true) { updates.install() }.disabled(updates.isBusy)
            } else {
                TextButton("Check now", filled: true) { updates.check() }.disabled(updates.isBusy)
            }
        }
        if let text = updates.text { line("") { note(text) } }
    }

    private var rule: some View { palette.line.frame(height: 1) }

    private var access: String {
        switch model.access {
        case .allowed: "Allowed"
        case .blocked: "Not allowed, or nothing was heard"
        case .waiting: "Waiting for your answer"
        case .unknown: "Not asked yet"
        }
    }

    private func line<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 16) {
            Text(label).foregroundStyle(palette.dim).frame(width: 128, alignment: .trailing)
            HStack(spacing: 8) { content() }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: label.isEmpty ? 20 : 28)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func setLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = "macOS refused: \(error.localizedDescription)"
        }
        login = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval { loginProblem = "Allow Loudmouth under Login Items in System Settings." }
    }

    @ViewBuilder private var apps: some View {
        let saved = model.savedApps
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Apps")
                Spacer()
                if !saved.isEmpty { Text("Show in panel").frame(width: 96) }
                Color.clear.frame(width: 64, height: 1)
            }
            .font(.system(size: 12))
            .foregroundStyle(palette.dim)
            .frame(height: 24)
            if saved.isEmpty {
                Text("Apps you change appear here.").foregroundStyle(palette.dim).frame(height: 34)
            } else if saved.count > 8 {
                ScrollView { rows(saved) }.frame(height: 34 * 8)
            } else {
                rows(saved)
            }
        }
    }

    private func rows(_ saved: [(id: String, app: SavedApp)]) -> some View {
        VStack(spacing: 0) {
            ForEach(saved, id: \.id) { id, app in
                let summary = model.summary(of: app)
                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(nsImage: Icons.icon(app.path)).resizable().frame(width: 22, height: 22).accessibilityHidden(true)
                        Text(app.name).font(.system(size: 14)).lineLimit(1)
                        Text(summary).font(.system(size: 12)).foregroundStyle(palette.dim).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Toggle("Show \(app.name) in panel", isOn: Binding { !app.hidden } set: { model.setHidden(!$0, id) })
                        .toggleStyle(SwitchStyle(showsLabel: false)).accessibilityLabel("Show \(app.name) in panel").frame(width: 96)
                    Group {
                        if !summary.isEmpty { TextButton("Reset") { model.reset(id) }.accessibilityLabel("Reset \(app.name)") }
                    }
                    .padding(.trailing, -8)
                    .frame(width: 64, alignment: .trailing)
                }
                .frame(height: 34)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            LogoView(shape: Logo.lockup, size: Logo.lockupSize, height: 12).foregroundStyle(palette.fill)
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").foregroundStyle(palette.dim)
            Spacer()
            Link("GitHub", destination: URL(string: "https://github.com/erkaracay/loudmouth")!)
            Link("Licence", destination: URL(string: "https://github.com/erkaracay/loudmouth/blob/main/LICENSE")!)
        }
        .foregroundStyle(palette.ink)
        .frame(height: 48)
    }
}

/// A row of options where one is chosen.
private struct Segments<Item: Hashable>: View {
    let label: String
    let items: [Item]
    let name: (Item) -> String
    let selected: Item
    let choose: (Item) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let on = item == selected
                Button { choose(item) } label: {
                    Text(name(item)).fontWeight(on ? .semibold : .regular)
                        .foregroundStyle(on ? palette.onFill : palette.ink)
                        .frame(width: 76, height: 28)
                        .background(on ? palette.fill : palette.track)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
