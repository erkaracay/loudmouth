import LoudmouthEngine
import XCTest
@testable import Loudmouth

final class SavedTests: XCTestCase {
    func testTheSliderSticksAtFullVolumeAndReachesTheLargestBoost() {
        let scale = VolumeScale(maximum: 4)
        XCTAssertEqual(scale.volume(at: 0), 0)
        XCTAssertEqual(scale.volume(at: 0.65), 1)
        XCTAssertEqual(scale.volume(at: 1), 4, accuracy: 1e-9)
        for volume in [0.0, 0.3, 1, 1.5, 2.6, 4] {
            XCTAssertEqual(scale.volume(at: scale.position(of: volume)), volume, accuracy: 1e-9)
        }
        XCTAssertEqual(VolumeScale.text(0.7), "70%")
        XCTAssertEqual(VolumeScale.text(1), "100%")
        XCTAssertEqual(VolumeScale.text(2.6), "2.6x")
    }

    func testDecibelsMoveInTenthsAndCanBeTyped() {
        XCTAssertEqual(Model.step(2.34), 2.3)
        XCTAssertEqual(Model.step(-40), -12)
        XCTAssertEqual(Decibels.value("2,3"), 2.3)
        XCTAssertEqual(Decibels.value(" -1.5 dB"), -1.5)
        XCTAssertEqual(Decibels.value("+15"), 12)
        XCTAssertNil(Decibels.value("loud"))
        for value: Float in [-10.4, -3, 0, 0.1, 4.5, 12] { XCTAssertEqual(Decibels.value(Decibels.text(value)), value) }
    }

    func testBuiltInPresetsCanBeEditedAndRestored() {
        var presets = Presets()
        let rock = presets.bands("Rock")
        var louder = rock
        louder[0] += 1
        presets.save("Rock", louder)
        XCTAssertTrue(presets.isEdited("Rock"))
        XCTAssertEqual(presets.bands("Rock"), louder)
        presets.restore("Rock")
        XCTAssertFalse(presets.isEdited("Rock"))
        XCTAssertEqual(presets.bands("Rock"), rock)
    }

    func testOwnPresetsGetFreeNames() {
        var presets = Presets()
        XCTAssertEqual(presets.suggestion(for: "Rock"), "My Rock")
        presets.save("My Rock", presets.bands("Rock"))
        XCTAssertEqual(presets.suggestion(for: "Rock"), "My Rock 2")
        XCTAssertEqual(presets.suggestion(for: "My Rock"), "My Rock 2")
        XCTAssertFalse(presets.isFree("rock"))
        XCTAssertFalse(presets.isFree(""))
        presets.rename("My Rock", to: "Loud")
        XCTAssertEqual(presets.all.last?.name, "Loud")
        presets.delete("Loud")
        XCTAssertEqual(presets.all.count, Presets.builtIn.count)
    }

    func testSettingsSurviveARestart() throws {
        let name = "loudmouth.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SavedStore(defaults)
        var saved = store.value
        saved.apps["a"] = SavedApp(name: "A", volume: 2.5, bands: Array(repeating: 1, count: 10), device: "x")
        saved.presets.save("Mine", Array(repeating: 2, count: 10))
        saved.appearance = .dark
        store.set(saved)
        store.flush()
        XCTAssertEqual(SavedStore(defaults).value, saved)
    }

    func testSettingsFromAnEarlierVersionAreKept() throws {
        var saved = Saved()
        saved.apps["a"] = SavedApp(name: "A", volume: 2.5, preset: "Rock")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        json["apps"] = ["a": ["name": "A", "volume": 2.5, "muted": false, "eqOn": true, "preset": "Rock", "hidden": false]]
        XCTAssertEqual(try JSONDecoder().decode(Saved.self, from: JSONSerialization.data(withJSONObject: json)), saved)
    }

    func testTheLargestBoostLimitsWhatWasSaved() {
        var saved = Saved()
        saved.maximumBoost = 2
        XCTAssertEqual(saved.engineSettings(for: SavedApp(name: "A", volume: 4)).volume, 2)
    }
}

final class ModelTests: XCTestCase {
    private func state(_ outputs: [String], output: String, playing: Bool = true) -> SoundState {
        var state = SoundState()
        state.outputs = outputs.map { .init(id: $0, name: $0.uppercased(), kind: "") }
        state.output = output
        state.effects = output
        state.apps = [.init(id: "b", name: "Beta", playing: playing), .init(id: "a", name: "alpha", playing: playing)]
        return state
    }

    private func model() -> Model { Model(store: SavedStore(nil), live: false) }

    func testOnlyPlayingAndAdjustedAppsAreListed() {
        let model = model()
        model.update(state(["mac"], output: "mac"))
        XCTAssertEqual(model.rows.map(\.name), ["alpha", "Beta"])
        model.edit(model.rows[0]) { $0.volume = 0.5 }
        model.update(state(["mac"], output: "mac", playing: false))
        XCTAssertEqual(model.rows.map(\.name), ["alpha"])
        model.reset("a")
        XCTAssertTrue(model.rows.isEmpty)
    }

    func testAnAppGoesHomeWhenItsDeviceLeavesAndBackWhenItReturns() {
        let model = model()
        model.update(state(["mac", "xm6"], output: "mac"))
        model.edit(model.rows[0]) { $0.device = "xm6" }
        XCTAssertEqual(model.groups.map(\.id), ["mac", "xm6"])
        model.update(state(["mac"], output: "mac"))
        XCTAssertEqual(model.groups.map(\.id), ["mac"])
        XCTAssertNil(model.notice, "Only the output is worth a sentence")
        model.update(state(["mac", "xm6"], output: "mac"))
        XCTAssertEqual(model.groups.map(\.id), ["mac", "xm6"])
    }

    func testItSaysWhenTheOutputDisconnects() {
        let model = model()
        model.update(state(["mac", "xm6"], output: "xm6"))
        XCTAssertNil(model.notice)
        model.update(state(["mac"], output: "mac"))
        XCTAssertEqual(model.notice, "XM6 disconnected. Output moved to MAC.")
    }

    func testTheOpenAppStaysOpenTheNextTime() {
        let store = SavedStore(nil)
        let model = Model(store: store, live: false)
        model.update(state(["mac"], output: "mac"))
        model.panelOpened()
        model.editing = "a"
        model.panelClosed()
        XCTAssertEqual(Model(store: store, live: false).editing, "a")
    }

    func testMetersRiseAtOnceAndFallSlowly() {
        XCTAssertEqual(Meters.height(of: 1), 1)
        XCTAssertEqual(Meters.height(of: 0), 0)
        XCTAssertEqual(Meters.height(of: 0.0631), 0.5, accuracy: 0.01)
        let meters = Meters()
        meters.show(["a": 1])
        for _ in 0..<20 { meters.show([:]) }
        XCTAssertFalse(meters.areEmpty)
        for _ in 0..<10 { meters.show([:]) }
        XCTAssertTrue(meters.areEmpty)
    }

    func testDeletingAPresetTakesItsAppsBackToFlat() {
        let model = model()
        model.update(state(["mac"], output: "mac"))
        model.setBand(0, 3.24, of: model.rows[0])
        XCTAssertEqual(model.rows[0].saved.bands?[0], 3.2)
        model.savePreset("Mine", for: model.rows[0])
        XCTAssertEqual(model.rows[0].saved.preset, "Mine")
        XCTAssertNil(model.rows[0].saved.bands)
        model.renamePreset("Mine", to: "Yours")
        XCTAssertEqual(model.rows[0].saved.preset, "Yours")
        model.deletePreset("Yours")
        XCTAssertEqual(model.bands(of: model.rows[0]), Presets.builtIn[0].bands)
    }
}
