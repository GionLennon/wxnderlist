import AppKit
import Testing
import WxCore
@testable import Wxnderlist

@MainActor @Suite struct ThemeEditsTests {
    @Test func uneditedSetsStayExact() {
        for theme in Theme.all {
            #expect(ThemeEdits().applying(to: theme) == theme)
            for dark in [false, true] {
                let set = theme.set(dark: dark)
                var side = ThemeEdits.Side()
                side.controls = -40
                let adjusted = side.applying(to: set)
                #expect(adjusted.colors.fillBase != set.colors.fillBase)
                #expect(adjusted.colors.fgPrimary == set.colors.fgPrimary)
                #expect(adjusted.colors.bgBase == set.colors.bgBase)
                #expect(adjusted.colors.accentButtons == set.colors.accentButtons)
                side.colors["fill.base"] = "#224466"
                #expect(side.applying(to: set).colors.fillBase == "#224466")
            }
        }
    }

    @Test func previewCancelAndSave() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = LocalThemes(directory: directory)
        let stored = WxCore.Appearance(theme: Theme.named("Classic"), mode: .system, fontChoice: "serif", soundOn: false)
        var edits = ThemeEdits()
        edits.dark.colors["primary"] = "#508AFF"
        edits.dark.colors["navSelected"] = "#123456"
        edits.dark.colors["checkbox"] = "#112233"
        edits.light.colors["on.ribbon"] = "#223344"
        local.preview = (stored.theme.id, edits, true)
        let appearance = local.appearance(stored)
        let palette = Palette(appearance, systemDark: false)
        #expect(palette.dark)
        #expect(appearance.font == .serif && !appearance.soundOn)
        #expect(palette.colors.navSelected == "#123456")
        #expect(palette.colors.filterOn == "#508AFF")
        #expect(palette.colors.pills == "#508AFF")
        #expect(palette.colors.fillBase == stored.theme.dark.colors.fillBase)
        #expect(palette.emptyCheckbox == Palette.color("#112233"))
        #expect(appearance.theme.light.colors.onRibbon == "#223344")
        #expect(appearance.theme.light.colors.onSolid == stored.theme.light.colors.onSolid)
        var updated = edits
        updated.dark.colors["checkbox"] = "#ABCDEF"
        local.preview = (stored.theme.id, updated, true)
        #expect(Palette(local.appearance(stored), systemDark: false).signature != palette.signature)
        local.preview = nil
        #expect(local.appearance(stored) == stored)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        try local.save(edits, for: stored.theme)
        let reopened = LocalThemes(directory: directory)
        #expect(reopened.edits(for: stored.theme) == edits)
        #expect(reopened.appearance(stored).mode == .system)
        #expect(reopened.edits(for: Theme.named("Notes")) == ThemeEdits())
    }

    @Test func dateAndCheckboxColorsStayIndependent() {
        let base = Theme.named("Notes")
        var edits = ThemeEdits()
        edits.light.colors = ["dateFill": "#FEEDDA", "dateInk": "#864211", "checkbox": "#FFEEDD"]
        let appearance = WxCore.Appearance(theme: edits.applying(to: base), mode: .light, fontChoice: "theme", soundOn: true)
        let palette = Palette(appearance, systemDark: true)
        #expect(palette.localColor("dateFill", fallback: palette.colors.pillsTint) == Palette.color("#FEEDDA"))
        #expect(palette.localColor("dateInk", fallback: palette.colors.pills) == Palette.color("#864211"))
        #expect(palette.colors.pills == base.light.colors.pills)
        #expect(palette.colors.pillsTint == base.light.colors.pillsTint)
        #expect(palette.colors.fillBase == base.light.colors.fillBase)
        #expect(palette.emptyCheckbox == Palette.color("#FFEEDD"))
        #expect(appearance.theme.dark == base.dark)
    }

    @Test func malformedColorsAreRejected() {
        #expect(ThemeEdits.Side.hex("abcdef") == "#ABCDEF")
        #expect(ThemeEdits.Side.hex("#123") == nil)
        #expect(ThemeEdits.Side.hex("#XYZXYZ") == nil)
        var edits = ThemeEdits.Side()
        edits.colors["unexpected"] = "#123456"
        #expect(!edits.valid)
        edits.colors = ["title": "ABCDEF"]
        #expect(!edits.valid)
    }
}

@MainActor @Suite struct NeutralRampTests {
    @Test func seedKeepsRoleLightness() {
        let base = Theme.named("Classic")
        var edits = ThemeEdits()
        edits.light.ramp = .init(seed: "#637F92")
        let applied = edits.applying(to: base)
        let seed = ColorSystem.M.oklch("#637F92")
        for key in ["fg.secondary", "fg.primary", "fill.base", "bg.base"] {
            let input = ColorSystem.M.oklch(base.light.values[key]!)
            let output = ColorSystem.M.oklch(applied.light.values[key]!)
            #expect(abs(input.lightness - output.lightness) < 0.003)
            if key == "fg.secondary" {
                #expect(abs(output.chroma - seed.chroma) < 0.003)
                #expect(abs(output.hue - seed.hue) < 2)
            }
        }
        #expect(applied.dark == base.dark)
        #expect(applied.light.colors.solidBase == base.light.colors.solidBase)
        edits.light.colors["bg.base"] = "#FFFFEE"
        #expect(edits.applying(to: base).light.colors.bgBase == "#FFFFEE")
    }

    @Test func hueWrapsAndGrayDoesNotIntroduceColor() {
        let a = ThemeEdits.Ramp.Point(hue: 350, chroma: 0.04)
        let b = ThemeEdits.Ramp.Point(hue: 10, chroma: 0.02)
        let middle = a.blended(to: b, fraction: 0.5)
        #expect(middle.hue == 0)
        #expect(abs(middle.chroma - 0.03) < 0.0001)
        let ramp = ThemeEdits.Ramp.splitTone
        #expect(ramp.point(at: 0.35).hue == 255)
        #expect(ramp.point(at: 0.55).chroma == 0)
        #expect(ramp.point(at: 0.75).hue == 80)
        #expect(ColorSystem.M.oklch(ramp.color(at: 0.25)).lightness < 0.25)
    }

    @Test func olderEditsAndNewRampsRoundTrip() throws {
        var edits = ThemeEdits()
        let encoder = JSONEncoder()
        let old = try encoder.encode(edits)
        #expect(!String(decoding: old, as: UTF8.self).contains("ramp"))
        #expect(try JSONDecoder().decode(ThemeEdits.self, from: old) == edits)
        edits.dark.ramp = .splitTone
        let saved = try encoder.encode(edits)
        #expect(try JSONDecoder().decode(ThemeEdits.self, from: saved) == edits)
        edits.dark.ramp?.shadows.chroma = -1
        #expect(!edits.dark.valid)
    }
}

@MainActor @Suite struct ThemeDialTests {
    @Test func preciseInput() {
        #expect(ThemeDial.hue.parse(" 255.5° ") == 255.5)
        #expect(ThemeDial.chroma.parse("0,0185") == 0.0185)
        #expect(ThemeDial.lift.parse("−.0123") == -0.0123)
        #expect(ThemeDial.lift.parse("-") == nil)
        #expect(ThemeDial.chroma.parse("-0.01") == nil)
        #expect(ThemeDial.adjustment.parse("101") == nil)
        #expect(ThemeDial.hue.parse("NaN") == nil)
    }

    @Test func nudgesAreBoundedAndReversible() {
        for dial in [ThemeDial.chroma, .lift, .adjustment, .hue] {
            let one = dial.nudged(0, direction: 1, fine: false)
            let ten = (0..<10).reduce(0.0) { n, _ in dial.nudged(n, direction: 1, fine: true) }
            #expect(one == ten)
            #expect(dial.nudged(one, direction: -1, fine: false) == 0)
            #expect(dial.nudged(dial.limits.upperBound, direction: 1, fine: false) == dial.limits.upperBound)
            #expect(dial.nudged(dial.limits.lowerBound, direction: -1, fine: true) == dial.limits.lowerBound)
            #expect(dial.parse(dial.display(one)) == one)
        }
    }
}

@MainActor @Suite struct ThemeGroupTests {
    let source = ["fg.primary": 20.0, "fg.secondary": 44.0, "fg.tertiary": 60.0]

    @Test func shiftAndSpread() {
        var edit = ThemeEdits.Adjustment(shift: 5, contrast: 25)
        #expect(edit.positions(.text, base: source) == ["fg.primary": 25, "fg.secondary": 55, "fg.tertiary": 75])
        edit.move("fg.primary", to: 15, group: .text, base: source)
        #expect(edit.positions(.text, base: source) == ["fg.primary": 15, "fg.secondary": 55, "fg.tertiary": 75])
        edit.contrast = -100
        edit.move("fg.secondary", to: 30, group: .text, base: source)
        #expect(edit.positions(.text, base: source) == ["fg.primary": 15, "fg.secondary": 30, "fg.tertiary": 15])
    }

    @Test func independentGroupsAndPinnedRoles() throws {
        for theme in Theme.all {
            for dark in [false, true] {
                let base = theme.set(dark: dark)
                var side = ThemeEdits.Side()
                side[.controls].shift = dark ? 5 : -5
                side[.controls].tint = "#809ABE"
                side.colors["fill.pressed"] = "#AABBCC"
                let set = side.applying(to: base)
                #expect(set.values["fill.pressed"] == "#AABBCC")
                #expect(set.values["fill.base"] != base.values["fill.base"])
                #expect(set.values["border.base"] == base.values["border.base"])
                #expect(set.values["fg.primary"] == base.values["fg.primary"])
                let data = try JSONEncoder().encode(side)
                let decoded = try JSONDecoder().decode(ThemeEdits.Side.self, from: data)
                #expect(decoded == side && decoded.valid)
                side[.controls] = .init()
                #expect(side.groups == nil)
            }
        }
    }
}

extension ThemeGroupTests {
    @Test func preciseLightness() {
        let dial = ThemeDial.level
        #expect(dial.nudged(22, direction: 1, fine: false) == 22.1)
        #expect(dial.nudged(22, direction: -1, fine: true) == 21.99)
        #expect(dial.parse("24,36") == 24.36)
        #expect(dial.display(25.1) == "25.10")
        #expect(ThemeDial.fittedRange([26.4, 20.2, 23, 24]) == 18...29)
        #expect(ThemeDial.fittedRange([100, 100]) == 98...100)
        #expect(ThemeDial.fittedRange([0, 0]) == 0...2)
        #expect(ThemeDial.fittedRange([0, 100]) == 0...100)
    }
}
