import AppKit

/// User-tunable options, persisted in UserDefaults.
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("DeskpetSettingsDidChange")

    /// The kind of pet. Only the cat exists so far; the others are listed as coming soon.
    enum Species: Int, CaseIterable {
        case cat, dog, parrot
        var title: String { ["Cat", "Dog", "Parrot"][rawValue] }
        var available: Bool { self == .cat }
    }

    enum Size: Int, CaseIterable {
        case small, medium, large
        var title: String { ["Small", "Medium", "Large"][rawValue] }
        var scale: CGFloat { [0.8, 1.0, 1.3][rawValue] }
    }

    enum Activity: Int, CaseIterable {
        case lazy, balanced, playful
        var title: String { ["Lazy (Naps a Lot)", "Balanced", "Playful"][rawValue] }
        var level: CGFloat { [0.5, 1.0, 1.7][rawValue] }
    }

    enum HouseSide: Int, CaseIterable {
        case right, left, hidden
        var title: String { ["Bottom Right Corner", "Bottom Left Corner", "Hidden"][rawValue] }
    }

    private let d = UserDefaults.standard
    private func int(_ key: String, _ def: Int) -> Int { d.object(forKey: key) == nil ? def : d.integer(forKey: key) }
    private func bool(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) == nil ? def : d.bool(forKey: key) }
    private func set(_ v: Any, _ key: String) {
        d.set(v, forKey: key)
        NotificationCenter.default.post(name: Settings.didChange, object: self)
    }

    var species: Species {
        get { Species(rawValue: int("species", 0)) ?? .cat }
        set { set(newValue.rawValue, "species") }
    }
    var breed: Breed {
        get { Breed(rawValue: int("breed", Breed.orangeTabby.rawValue)) ?? .orangeTabby }
        set { set(newValue.rawValue, "breed") }
    }
    var furColor: FurColor {
        get { FurColor(rawValue: int("furColor", 0)) ?? .breedDefault }
        set { set(newValue.rawValue, "furColor") }
    }
    var size: Size {
        get { Size(rawValue: int("size", Size.medium.rawValue)) ?? .medium }
        set { set(newValue.rawValue, "size") }
    }
    var activity: Activity {
        get { Activity(rawValue: int("activity", Activity.balanced.rawValue)) ?? .balanced }
        set { set(newValue.rawValue, "activity") }
    }
    var houseSide: HouseSide {
        get { HouseSide(rawValue: int("houseSide", 0)) ?? .right }
        set { set(newValue.rawValue, "houseSide") }
    }
    var name: String {
        get { d.string(forKey: "name") ?? "Mochi" }
        set { set(newValue, "name") }
    }
    var petting: Bool { get { bool("petting", true) } set { set(newValue, "petting") } }
    /// Listen to the microphone for the pet's name and commands. Off unless turned on.
    /// Show what the pet says as little speech bubbles ("Coming!", "Zzz…") instead of just emoji.
    var speech: Bool { get { bool("speech", false) } set { set(newValue, "speech") } }
    var voice: Bool { get { bool("voice", false) } set { set(newValue, "voice") } }
    var sounds: Bool { get { bool("sounds", false) } set { set(newValue, "sounds") } }
    var paused: Bool { get { bool("paused", false) } set { set(newValue, "paused") } }

    /// 0…1. Applied straight away, without rebuilding the menu, so the slider can drag it.
    var volume: Float {
        get { d.object(forKey: "volume") == nil ? 0.6 : d.float(forKey: "volume") }
        set { d.set(newValue, forKey: "volume"); SoundEngine.shared.volume = newValue }
    }
}
