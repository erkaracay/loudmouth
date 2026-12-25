import Foundation

/// EQ curves by name. Built-in ones can be edited, and restored to how they shipped.
struct Presets: Codable, Equatable {
    struct Preset: Codable, Equatable {
        var name: String
        var bands: [Float]
    }

    static let builtIn: [Preset] = [
        Preset(name: "Flat", bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(name: "Bass lift", bands: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        Preset(name: "Vocal", bands: [-3, -2, -1, 1, 3, 4, 3.5, 2, 0.5, 0]),
        Preset(name: "Rock", bands: [4, 3, 1.5, 0, -1, -0.5, 1, 2.5, 3.5, 3.5]),
        Preset(name: "Electronic", bands: [5, 4.5, 2, 0, -2, 1, 0.5, 2, 4, 4.5]),
        Preset(name: "Night", bands: [-5, -3, 0, 1, 2, 2, 1, 0, -2, -4]),
    ]

    /// Built-in presets the user changed, by name.
    private(set) var edited: [String: [Float]] = [:]
    private(set) var own: [Preset] = []

    var all: [Preset] { Self.builtIn.map { Preset(name: $0.name, bands: edited[$0.name] ?? $0.bands) } + own }

    func bands(_ name: String) -> [Float] { all.first { $0.name == name }?.bands ?? Self.builtIn[0].bands }
    func isBuiltIn(_ name: String) -> Bool { Self.builtIn.contains { $0.name == name } }
    func isEdited(_ name: String) -> Bool { edited[name] != nil }

    /// Names are compared without case, so "rock" cannot sit next to "Rock".
    func isFree(_ name: String) -> Bool {
        !name.isEmpty && !all.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// "My Rock", then "My Rock 2" and so on.
    func suggestion(for name: String) -> String {
        let base = name.hasPrefix("My ") ? name : "My " + name
        if isFree(base) { return base }
        return (2...).lazy.map { "\(base) \($0)" }.first(where: isFree)!
    }

    mutating func save(_ name: String, _ bands: [Float]) {
        if let original = Self.builtIn.first(where: { $0.name == name }) {
            edited[name] = original.bands == bands ? nil : bands
        } else if let i = own.firstIndex(where: { $0.name == name }) {
            own[i].bands = bands
        } else {
            own.append(Preset(name: name, bands: bands))
        }
    }

    mutating func restore(_ name: String) { edited[name] = nil }

    mutating func rename(_ name: String, to new: String) {
        if let i = own.firstIndex(where: { $0.name == name }) { own[i].name = new }
    }

    mutating func delete(_ name: String) { own.removeAll { $0.name == name } }
}
