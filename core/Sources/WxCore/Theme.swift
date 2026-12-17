import Foundation

/// The built-in themes (see `ColorSystem`). A theme is a light and a
/// dark set of the colour system's variables, from the theme builder's export
/// (fixtures/color-system.json, written into BuiltInThemes.swift by
/// bin/gen-themes). The account's appearance setting picks the set: the
/// device's, or always light or dark.
///
/// Themes are per account and not shared (the `theme`, `appearance`, `font`
/// and `sound` settings). Each theme also brings a font, a completion sound
/// and a widget look; the font can be overridden and the sound turned off.
public struct Theme: Sendable, Equatable, Identifiable {
    /// The builder's id ("classic").
    public let id: String
    /// The name stored in the `theme` setting and shown ("Classic").
    public let name: String
    public let note: String
    public let light: ColorSet
    public let dark: ColorSet

    public var font: Font { Self.personas[id]?.0 ?? .rounded }
    public var sound: Sound { Self.personas[id]?.1 ?? .pop }
    public var widget: WidgetStyle { Self.personas[id]?.2 ?? .soft }

    public init(id: String, name: String, note: String, light: ColorSet, dark: ColorSet) {
        self.id = id
        self.name = name
        self.note = note
        self.light = light
        self.dark = dark
    }

    /// The set for a mode.
    public func set(dark isDark: Bool) -> ColorSet { isDark ? dark : light }

    public enum Font: String, Sendable, CaseIterable {
        case rounded, serif, mono, grotesk
        public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }

    public enum WidgetStyle: String, Sendable { case soft, outline, solid }

    /// A completion sound: a few short oscillator notes (synthesized, no audio files).
    public enum Sound: String, Sendable, CaseIterable {
        case pop, paper, typewriter, synth, wood, arcade, chime, pencil

        public struct Spec: Sendable, Equatable {
            public enum Wave: String, Sendable { case sine, triangle, square, sawtooth }
            public let label: String
            public let wave: Wave
            /// Frequencies in Hz, played one after another.
            public let notes: [Double]
            /// Seconds between note starts.
            public let gap: Double
            /// Seconds each note lasts.
            public let length: Double
            public let volume: Double
        }

        public var spec: Spec {
            switch self {
            case .pop: Spec(label: String(localized: "Pop"), wave: .sine, notes: [784, 1175], gap: 0.06, length: 0.18, volume: 0.14)
            case .paper: Spec(label: String(localized: "Paper"), wave: .triangle, notes: [523, 392], gap: 0.05, length: 0.12, volume: 0.12)
            case .typewriter: Spec(label: String(localized: "Typewriter"), wave: .square, notes: [1760, 2637], gap: 0.03, length: 0.04, volume: 0.05)
            case .synth: Spec(label: String(localized: "Synth"), wave: .sawtooth, notes: [440, 659, 880], gap: 0.06, length: 0.16, volume: 0.05)
            case .wood: Spec(label: String(localized: "Wood"), wave: .sine, notes: [330, 495], gap: 0.05, length: 0.1, volume: 0.2)
            case .arcade: Spec(label: String(localized: "Arcade"), wave: .square, notes: [659, 988, 1319], gap: 0.05, length: 0.08, volume: 0.05)
            case .chime: Spec(label: String(localized: "Chime"), wave: .sine, notes: [1047, 1319, 1568], gap: 0.08, length: 0.5, volume: 0.08)
            case .pencil: Spec(label: String(localized: "Pencil"), wave: .triangle, notes: [1568], gap: 0, length: 0.06, volume: 0.08)
            }
        }
    }

    /// Each theme's font, completion sound and widget look.
    static let personas: [String: (Font, Sound, WidgetStyle)] = [
        "classic": (.rounded, .pop, .soft), "notes": (.grotesk, .pencil, .outline),
        "ctp": (.rounded, .chime, .soft), "rp": (.serif, .chime, .soft),
        "ayu": (.grotesk, .synth, .soft), "everforest": (.serif, .wood, .soft),
        "mint": (.rounded, .pop, .soft), "purple": (.grotesk, .synth, .solid),
    ]

    public static let defaultName = "Classic"

    /// What the older themes (before the colour system) became. Settings keep
    /// accepting their names from older apps; any not listed here is Classic.
    public static let formerNames: [String: String] = [
        "Catppuccin Latte": "Catppuccin", "Catppuccin Macchiato": "Catppuccin",
        "Rosé Pine Dawn": "Rosé Pine", "Ayu Mirage": "Ayu",
        "Everforest Dark": "Everforest", "Everforest Light": "Everforest",
        "Dark Notes": "Notes",
    ]

    /// The older themes that were dark. Someone still on one who never chose an
    /// appearance sees Dark, the way they left it, not System. ("Rosé Pine" was
    /// dark too, but it's also a new theme's name, so it isn't here.)
    public static let formerDarkNames: Set<String> = [
        "Dark Graphite", "Charcoal", "Solarized Dark", "Panic Mode", "Gotham", "Dracula", "Toothpaste", "Cobalt", "Dieci", "Ayu Mirage", "Nord", "Dark Notes", "Lighthaus", "Tokyo Night", "Academia", "Atom", "Catppuccin Macchiato", "Shibuya Jazz", "Shibuya Lo-fi", "Everforest Dark",
    ]

    /// The theme called `name` (or an older theme's successor), or Classic.
    public static func named(_ name: String?) -> Theme {
        let name = name.map { formerNames[$0] ?? $0 }
        return all.first { $0.name == name } ?? all.first { $0.name == defaultName }!
    }
}
