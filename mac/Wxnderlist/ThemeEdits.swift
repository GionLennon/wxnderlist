import Foundation
import WxCore

extension Notification.Name {
    static let localPaletteChanged = Notification.Name("WxLocalPaletteChanged")
}

/// Store authored values only. Unset accents continue to follow the core fallback graph.
struct ThemeEdits: Codable, Equatable {
    /// Three points on the lightness axis. A seed supplies hue and chroma,
    /// while each role keeps its own lightness and relative contrast.
    struct Ramp: Codable, Equatable {
        struct Point: Codable, Equatable {
            var hue: Double
            var chroma: Double
            var lift = 0.0

            var valid: Bool {
                (0...360).contains(hue) && (0...0.4).contains(chroma) && (-0.1...0.1).contains(lift)
            }

            func blended(to next: Point, fraction t: Double) -> Point {
                let delta = (next.hue - hue + 540).truncatingRemainder(dividingBy: 360) - 180
                let h = chroma == 0 ? next.hue : next.chroma == 0 ? hue
                    : (hue + delta * t + 360).truncatingRemainder(dividingBy: 360)
                return Point(hue: h, chroma: chroma + (next.chroma - chroma) * t,
                             lift: lift + (next.lift - lift) * t)
            }
        }

        let seed: String
        var shadows: Point
        var middle: Point
        var highlights: Point

        init(seed: String) {
            self.seed = seed
            let lch = ColorSystem.M.oklch(seed)
            let point = Point(hue: lch.hue, chroma: lch.chroma)
            shadows = point
            middle = point
            highlights = point
        }

        var valid: Bool {
            Side.hex(seed) == seed && shadows.valid && middle.valid && highlights.valid
        }

        func point(at lightness: Double) -> Point {
            let t = min(1, max(0, abs(lightness - 0.55) / 0.4))
            return middle.blended(to: lightness < 0.55 ? shadows : highlights, fraction: t)
        }

        func color(at lightness: Double) -> String {
            let point = point(at: lightness)
            return ColorSystem.M.color(lightness + point.lift, point.chroma, point.hue)
        }

        static var splitTone: Ramp {
            var ramp = Ramp(seed: "#73747A")
            ramp.shadows = Point(hue: 255, chroma: 0.025, lift: -0.035)
            ramp.highlights = Point(hue: 80, chroma: 0.018, lift: -0.012)
            // Let the two hues meet through gray instead of crossing a saturated color.
            ramp.middle = Point(hue: 255, chroma: 0)
            return ramp
        }
    }

    enum Group: String, CaseIterable {
        case surfaces = "Surfaces", borders = "Borders", controls = "Controls", text = "Text"

        // The first role anchors contrast, independently of the appearance.
        var keys: [String] {
            switch self {
            case .surfaces: ["bg.raised", "bg.base", "bg.sunken", "bg.selected"]
            case .borders: ["border.subtle", "border.base"]
            case .controls: ["fill.base", "fill.hover", "fill.pressed"]
            case .text: ["fg.primary", "fg.secondary", "fg.tertiary"]
            }
        }

        var labels: [String] {
            switch self {
            case .surfaces: ["Raised", "Base", "Sunken", "Selected"]
            case .borders: ["Subtle", "Base"]
            case .controls: ["Rest", "Hover", "Pressed"]
            case .text: ["Primary", "Secondary", "Tertiary"]
            }
        }
    }

    struct Adjustment: Codable, Equatable {
        var shift = 0.0
        var contrast = 0.0
        var offsets: [String: Double] = [:]
        var tint: String?

        func valid(for group: Group) -> Bool {
            (-100...100).contains(shift) && (-100...100).contains(contrast)
                && offsets.allSatisfy { group.keys.contains($0.key) && (-500000...500000).contains($0.value) }
                && (tint.map { Side.hex($0) == $0 } ?? true)
        }

        /// Values are L points (0–100). Clamp only at rendering time so dragging
        /// back from white or black recovers the original spacing.
        func positions(_ group: Group, base: [String: Double]) -> [String: Double] {
            let first = group.keys[0]
            let pivot = base[first]! + offsets[first, default: 0]
            return Dictionary(uniqueKeysWithValues: group.keys.map { key in
                let l = base[key]! + offsets[key, default: 0]
                return (key, pivot + shift + (l - pivot) * (1 + contrast / 100))
            })
        }

        mutating func move(_ key: String, to target: Double, group: Group, base: [String: Double]) {
            var desired = positions(group, base: base)
            desired[key] = max(0, min(100, target))
            // A collapsed scale has no inverse. Start from the coincident handles.
            if contrast == -100 { contrast = 0 }
            let pivot = desired[group.keys[0]]!
            for role in group.keys {
                offsets[role] = pivot - shift + (desired[role]! - pivot) / (1 + contrast / 100) - base[role]!
            }
        }
    }

    struct Side: Codable, Equatable {
        // Optional for files exported before group adjustments existed.
        var groups: [String: Adjustment]?

        subscript(group: Group) -> Adjustment {
            get { groups?[group.rawValue] ?? Adjustment() }
            set {
                var all = groups ?? [:]
                all[group.rawValue] = newValue == Adjustment() ? nil : newValue
                groups = all.isEmpty ? nil : all
            }
        }

        var ramp: Ramp?
        var brightness = 0.0
        var warmth = 0.0
        var tint = 0.0
        var surfaces = 0.0
        var controls = 0.0
        var borders = 0.0
        var text = 0.0
        var colors: [String: String] = [:]

        static func hex(_ input: String) -> String? {
            let digits = input.hasPrefix("#") ? String(input.dropFirst()) : input
            guard digits.utf8.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            return "#" + digits.uppercased()
        }

        // Preserve the starting point of previously saved contrast edits.
        func neutrals(_ base: ColorSet) -> [String: String] {
            var values = base.values
            let paper = values["bg.raised"]!
            let ground = values["bg.base"]!
            for (key, original) in base.values {
                let amount: Double
                switch key {
                case "bg.raised": amount = 0
                case "bg.base", "bg.sunken", "bg.selected": amount = surfaces
                case "fill.base", "fill.hover", "fill.pressed": amount = controls
                case "border.subtle", "border.base": amount = borders
                case "fg.primary", "fg.secondary", "fg.tertiary": amount = text
                default: continue
                }
                if ramp == nil && amount == 0 && warmth == 0 && tint == 0 && brightness == 0 { continue }
                let anchor = key == "border.subtle" ? ground : paper
                let shade = ColorSystem.M.mixOk(anchor, original, 1 + amount / 100)
                if let ramp {
                    values[key] = ramp.color(at: ColorSystem.M.oklch(shade).lightness + brightness / 650)
                } else {
                    values[key] = ColorSystem.M.adjusted(shade, lightness: brightness / 650,
                                                         warmth: warmth / 100, tint: tint / 100)
                }
            }
            return values
        }

        static func lightness(_ group: Group, in values: [String: String]) -> [String: Double] {
            Dictionary(uniqueKeysWithValues: group.keys.map { ($0, 100 * ColorSystem.M.oklch(values[$0]!).lightness) })
        }

        func applying(to base: ColorSet) -> ColorSet {
            if self == Side() { return base }
            var values = neutrals(base)
            for group in Group.allCases {
                let edit = self[group]
                guard edit != Adjustment() else { continue }
                let levels = Self.lightness(group, in: values)
                let targets = edit.positions(group, base: levels)
                for key in group.keys {
                    if edit.tint == nil && abs(targets[key]! - levels[key]!) < 1e-8 { continue }
                    let l = targets[key]! / 100
                    let ink = ColorSystem.M.oklch(edit.tint ?? values[key]!)
                    if let ramp, edit.tint == nil {
                        let tone = ramp.point(at: l)
                        values[key] = ColorSystem.M.color(l, tone.chroma, tone.hue)
                    } else {
                        values[key] = ColorSystem.M.color(l, ink.chroma, ink.hue)
                    }
                }
            }
            // Primary is a shortcut for the interactive accents. Never change the button style implicitly.
            if let primary = colors["primary"] {
                for key in ["pills", "link", "due", "dueToday", "filters", "navActive", "detailActions"] {
                    values[key] = primary
                }
                values["navSelected"] = ColorSystem.M.mixOk(values["bg.base"]!, primary, base.dark ? 0.28 : 0.16)
                values["navIcon"] = values["fg.secondary"]
            }
            if colors["solid.base"] != nil { values["solid.hover"] = nil }
            for (key, color) in colors where key != "primary" { values[key] = color }
            if colors["on.ribbon"] != nil, values["ribbon"] == nil {
                values["ribbon"] = values["solid.base"]
            }
            return ColorSet(dark: base.dark, values: values)
        }

        var valid: Bool {
            (groups?.allSatisfy { name, edit in
                guard let group = Group(rawValue: name) else { return false }
                return edit.valid(for: group)
            } ?? true) && (ramp?.valid ?? true) && [brightness, warmth, tint, surfaces, controls, borders, text].allSatisfy { (-100...100).contains($0) }
                && colors.allSatisfy { key, value in
                    (ColorSystem.variables.contains(key) || ["primary", "checkbox", "on.ribbon", "dateEmpty", "dateFill", "dateInk", "dateLateFill"].contains(key))
                        && Self.hex(value) == value
                }
        }
    }

    var light = Side()
    var dark = Side()
    subscript(isDark: Bool) -> Side {
        get { isDark ? dark : light }
        set { if isDark { dark = newValue } else { light = newValue } }
    }

    func applying(to theme: Theme) -> Theme {
        Theme(id: theme.id, name: theme.name, note: theme.note,
              light: light.applying(to: theme.light), dark: dark.applying(to: theme.dark))
    }
}

/// Each signed-in Mac store has its own local color adjustments. The account's
/// synchronized theme, font, and appearance settings stay untouched.
final class LocalThemes {
    let windows = NSHashTable<AppModel>.weakObjects()
    // Coalesce color-panel events. Palette changes must not schedule background
    // work such as notification reconciliation, Spotlight or widget snapshots.
    private var queued = false
    func redraw() {
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            queued = false
            let models = windows.allObjects
            for model in models { model.paletteCache = nil }
            models.first?.applyAppAppearance()
            for model in models {
                NotificationCenter.default.post(name: .localPaletteChanged, object: model)
            }
        }
    }

    let directory: URL
    private var saved: [String: ThemeEdits] = [:]
    var preview: (id: String, edits: ThemeEdits, dark: Bool)?

    init(directory: URL) { self.directory = directory }

    private func file(_ theme: Theme) -> URL {
        directory.appendingPathComponent("theme-\(theme.id).json")
    }

    func edits(for theme: Theme) -> ThemeEdits {
        if let hit = saved[theme.id] { return hit }
        let decoded = try? JSONDecoder().decode(ThemeEdits.self, from: Data(contentsOf: file(theme)))
        let edits = decoded.flatMap { $0.light.valid && $0.dark.valid ? $0 : nil } ?? ThemeEdits()
        saved[theme.id] = edits
        return edits
    }

    func save(_ edits: ThemeEdits, for theme: Theme) throws {
        guard edits.light.valid && edits.dark.valid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(edits).write(to: file(theme), options: .atomic)
        saved[theme.id] = edits
    }

    func mode(_ stored: WxCore.Appearance) -> WxCore.Appearance.Mode {
        guard let preview, preview.id == stored.theme.id else { return stored.mode }
        return preview.dark ? .dark : .light
    }

    func appearance(_ stored: WxCore.Appearance) -> WxCore.Appearance {
        let active = preview.flatMap { $0.id == stored.theme.id ? $0 : nil }
        let edits = active?.edits ?? self.edits(for: stored.theme)
        let mode = mode(stored)
        return WxCore.Appearance(theme: edits.applying(to: stored.theme), mode: mode,
                                 fontChoice: stored.fontChoice, soundOn: stored.soundOn)
    }
}

/// Shared by the numeric fields, nudge buttons and continuous sliders.
enum ThemeDial {
    case adjustment, level, hue, chroma, lift

    static func fittedRange(_ levels: [Double]) -> ClosedRange<Double> {
        guard let low = levels.min(), let high = levels.max() else { return 0...100 }
        let padding = max(2, (high - low) * 0.15)
        return max(0, floor(low - padding))...min(100, ceil(high + padding))
    }

    var limits: ClosedRange<Double> {
        switch self {
        case .adjustment: -100...100
        case .level: 0...100
        case .hue: 0...360
        case .chroma: 0...0.4
        case .lift: -0.1...0.1
        }
    }

    var scale: Double {
        switch self {
        case .adjustment, .hue: 10
        case .level: 100
        case .chroma, .lift: 10000
        }
    }

    func rounded(_ value: Double) -> Double {
        let clamped = min(limits.upperBound, max(limits.lowerBound, value))
        let ticks = (clamped * scale).rounded()
        return ticks == 0 ? 0 : ticks / scale
    }

    func nudged(_ value: Double, direction: Int, fine: Bool) -> Double {
        rounded(value + Double(direction) * (fine ? 1 : 10) / scale)
    }

    func parse(_ text: String) -> Double? {
        var number = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")
        if self == .hue && number.hasSuffix("°") { number.removeLast() }
        guard number.allSatisfy({ "0123456789.+-".contains($0) }),
              let value = Double(number), limits.contains(value) else { return nil }
        return rounded(value)
    }

    func display(_ value: Double) -> String {
        String(format: scale == 10 ? "%.1f" : scale == 100 ? "%.2f" : "%.4f", rounded(value))
    }
}
