import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WxCore

/// A non-modal inspector. The document windows themselves are the preview.
final class ThemeEditorController: NSWindowController, NSWindowDelegate {
    /// Off unless turned on for this Mac: `defaults write <the app's bundle ID> ThemeEditor -bool YES`,
    /// then open the app again and choose View ▸ Edit Theme…. What it saves stays on this Mac.
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "ThemeEditor") }

    private static var current: ThemeEditorController?
    private let model: AppModel
    private let theme: Theme

    static func show(_ model: AppModel) {
        let owner = model.primary ?? model
        if let old = current, old.model !== owner || old.theme.id != owner.store.appearance().theme.id {
            old.close()
        }
        if current == nil { current = ThemeEditorController(owner) }
        current?.window?.makeKeyAndOrderFront(nil)
    }

    private init(_ model: AppModel) {
        self.model = model
        theme = model.store.appearance().theme
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 640),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        super.init(window: panel)
        panel.delegate = self
        panel.title = String(localized: "Edit Theme")
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.contentMinSize = NSSize(width: 320, height: 400)
        let edits = model.localThemes.edits(for: theme)
        let dark = model.palette.dark
        let editor = ThemeEditor(theme: theme, edits: edits, dark: dark,
                                 preview: { [weak self] in self?.preview($0, dark: $1) },
                                 finish: { [weak self] in self?.finish($0) })
        let host = NSHostingView(rootView: editor)
        host.sizingOptions = [.minSize]
        panel.contentView = host
        panel.setContentSize(NSSize(width: 340, height: 640))
        if let screen = NSApp.mainWindow?.screen ?? NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - panel.frame.width - 16, y: frame.maxY - 24))
        }
        panel.setFrameAutosaveName("WxThemeEditor")
        NotificationCenter.default.addObserver(self, selector: #selector(checkTheme), name: .storeDidChange, object: model)
        preview(edits, dark: dark)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func checkTheme() {
        if model.store.appearance().theme.id != theme.id { close() }
    }

    private func preview(_ edits: ThemeEdits, dark: Bool) {
        model.localThemes.preview = (theme.id, edits, dark)
        model.localThemes.redraw()
    }

    private func finish(_ edits: ThemeEdits?) {
        do {
            if let edits { try model.localThemes.save(edits, for: theme) }
            close()
        } catch { NSApp.presentError(error) }
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        model.localThemes.preview = nil
        model.localThemes.redraw()
        Self.current = nil
    }
}

extension AppDelegate {
    @objc func editTheme(_ sender: Any?) {
        guard let model else { return NSSound.beep() }  // signed out
        ThemeEditorController.show(model)
    }
}

private extension ThemeEdits.Group {
    // Keep the contrast anchor independent of the inspector's display order.
    var displayOrder: [Int] {
        self == .surfaces ? [3, 0, 1, 2] : Array(keys.indices)
    }
}

private struct ThemeEditor: View {
    let theme: Theme
    @State var edits: ThemeEdits
    @State var dark: Bool
    let preview: (ThemeEdits, Bool) -> Void
    let finish: (ThemeEdits?) -> Void
    @State private var original = false
    @State private var expanded = "Surfaces"
    @State private var undoReset: ThemeEdits?
    @State private var error: String?

    private var side: Binding<ThemeEdits.Side> {
        Binding(get: { edits[dark] }, set: { edits[dark] = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                HStack {
                    Text(theme.name).font(.title2.bold())
                    Spacer()
                    Picker("Appearance", selection: $dark) {
                        Label { Text("Light") } icon: { Image(icon: "sun.max") }.tag(false)
                        Label { Text("Dark") } icon: { Image(icon: "moon") }.tag(true)
                    }.labelsHidden().labelStyle(.iconOnly).pickerStyle(.segmented).fixedSize()
                }
            }.padding(16)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    let base = theme.set(dark: dark)
                    let colors = displayColors(edits[dark].applying(to: base))
                    section("Neutral palette", keys: ["bg.raised", "fill.base", "fg.tertiary", "fg.secondary", "fg.primary"], colors: colors) {
                        NeutralEditor(side: side, seed: base.colors.fgSecondary)
                        if edits[dark].ramp == nil {
                            slider("Temperature", side.warmth)
                            slider("Tint", side.tint)
                        }
                        slider("Brightness", side.brightness)
                    }
                    ForEach(ThemeEdits.Group.allCases, id: \.self) { family in
                        section(family.rawValue, keys: family.displayOrder.map { family.keys[$0] }, colors: colors) {
                            GroupInspector(family: family, base: base, colors: colors, side: side)
                        }
                    }
                    section("Accents", keys: ["primary", "solid.base", "fg.danger"], colors: colors) {
                        group("Colors", ["primary", "solid.base", "fg.danger"], colors)
                    }
                    section("Overrides", keys: [], colors: colors) {
                        group("Sidebar", ["navIcon", "navSelected", "navActive"], colors)
                        group("List", ["title", "filters", "checkbox", "on.solid", "ribbon", "on.ribbon"], colors)
                        group("Dates", ["dateEmpty", "dateFill", "dateInk", "dateLateFill", "due", "dueToday"], colors)
                        group("Detail", ["pills", "detailActions", "link"], colors)
                        group("Actions", ["buttons", "border.selected"], colors)
                        DisclosureGroup("All variables") {
                            group("Surfaces & controls", ColorSystem.required, colors, raw: true)
                            group("Accents", ColorSystem.accents, colors, raw: true)
                        }
                    }
                }.padding(.horizontal, 16).disabled(original).id(dark)
            }
            Divider()
            VStack(spacing: 10) {
                HStack {
                    Toggle("Original", isOn: $original).toggleStyle(.button)
                        .help("Compare with the built-in colors")
                    Spacer()
                    Menu {
                        Button(dark ? "Reset Dark" : "Reset Light") {
                            undoReset = edits
                            edits[dark] = .init()
                            original = false
                        }
                        Button("Undo Reset") {
                            if let undoReset { edits = undoReset }
                            undoReset = nil
                        }.disabled(undoReset == nil)
                        Divider()
                        Button("Import Colors…") { transfer(importing: true) }
                        Button("Export Colors…") { transfer(importing: false) }
                    } label: { Image(icon: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize()
                    Button("Cancel") { finish(nil) }.keyboardShortcut(.cancelAction)
                    Button("Save") { finish(edits) }.keyboardShortcut("s", modifiers: .command)
                }
                Text("Both appearances are saved on this Mac only.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(14)
        }
        .frame(minWidth: 320, minHeight: 400)
        .onChange(of: edits) { _, value in preview(original ? ThemeEdits() : value, dark) }
        .onChange(of: dark) { _, value in preview(original ? ThemeEdits() : edits, value) }
        .onChange(of: original) { _, value in preview(value ? ThemeEdits() : edits, dark) }
        .alert("Theme file", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func section<Content: View>(_ name: String, keys: [String], colors: [String: String],
                                        @ViewBuilder content: () -> Content) -> some View {
        let open = expanded == name
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expanded = open ? "" : name }
            } label: {
                HStack(spacing: 9) {
                    Image(icon: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(name).font(.headline)
                    Spacer()
                    if keys.isEmpty {
                        Text("\(edits[dark].colors.count)").monospacedDigit().foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 1) {
                            ForEach(keys, id: \.self) { key in
                                Color(nsColor: Palette.color(colors[key]!)).help(key + "  " + colors[key]!)
                            }
                        }.frame(width: 100, height: 22).clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.primary.opacity(0.10), lineWidth: 1))
                    }
                }.frame(height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .padding(.bottom, 18)
            }
            Divider()
        }
    }

    private func slider(_ label: LocalizedStringKey, _ binding: Binding<Double>) -> some View {
        PrecisionControl(title: label, value: binding, dial: .adjustment).id(dark)
    }

    private func displayColors(_ set: ColorSet) -> [String: String] {
        var colors = set.resolved
        colors["on.ribbon"] = set.colors.onRibbon
        colors["primary"] = edits[dark].colors["primary"] ?? set.colors.filterOn
        colors["checkbox"] = colors["checkbox"] ?? set.colors.fillBase
        for key in ["dateEmpty", "dateInk"] { colors[key] = colors[key] ?? set.colors.pills }
        for key in ["dateFill", "dateLateFill"] { colors[key] = colors[key] ?? set.colors.pillsTint }
        return colors
    }

    private static let names = [
        "dateEmpty": "Empty field", "dateFill": "Set background", "dateInk": "Set text",
        "dateLateFill": "Overdue background",
        "primary": "Primary", "solid.base": "Completion", "fg.danger": "Danger", "navIcon": "List icons",
        "navSelected": "Selected background", "navActive": "Selected text & icon", "title": "Title",
        "filters": "Selected filter", "checkbox": "Empty checkbox", "on.solid": "Completion mark",
        "ribbon": "Ribbon", "on.ribbon": "Star", "due": "Due date", "dueToday": "Today",
        "pills": "When & Who", "detailActions": "Detail controls", "link": "Links",
        "buttons": "Buttons", "border.selected": "Focus ring"
    ]

    private func group(_ label: LocalizedStringKey, _ keys: [String], _ colors: [String: String], raw: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(.headline)
            ForEach(keys, id: \.self) { key in
                let name = raw ? key : Self.names[key] ?? key
                ThemeColorRow(name: name, hex: colors[key]!,
                              override: Binding(get: { edits[dark].colors[key] },
                                                set: { edits[dark].colors[key] = $0 }))
                    .id(key + String(dark))
            }
        }
    }

    private func transfer(importing: Bool) {
        do {
            if importing {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let colors = try JSONDecoder().decode(ThemeEdits.self, from: Data(contentsOf: url))
                guard colors.light.valid && colors.dark.valid else { throw CocoaError(.fileReadCorruptFile) }
                edits = colors
                original = false
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = theme.name + ".json"
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(edits).write(to: url, options: .atomic)
            }
        } catch { self.error = error.localizedDescription }
    }
}

private struct GroupInspector: View {
    let family: ThemeEdits.Group
    let base: ColorSet
    let colors: [String: String]
    @Binding var side: ThemeEdits.Side
    @State private var fit = true
    @State private var drag: (range: ClosedRange<Double>, start: Double)?

    private var edit: Binding<ThemeEdits.Adjustment> {
        Binding(get: { side[family] }, set: { side[family] = $0 })
    }

    private func gradient(_ range: ClosedRange<Double>, hex: String) -> [Color] {
        let tint = side[family].tint
        let ink = ColorSystem.M.oklch(tint ?? hex)
        return (0...20).map { i in
            let l = (range.lowerBound + (range.upperBound - range.lowerBound) * Double(i) / 20) / 100
            let point = tint == nil ? side.ramp?.point(at: l) : nil
            let hex = ColorSystem.M.color(l, point?.chroma ?? ink.chroma, point?.hue ?? ink.hue)
            return Color(nsColor: Palette.color(hex))
        }
    }

    private func track(_ value: Binding<Double>, range: ClosedRange<Double>, hex: String) -> some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 16)
            let span = range.upperBound - range.lowerBound
            let fraction = (value.wrappedValue - range.lowerBound) / span
            ZStack(alignment: .leading) {
                LinearGradient(colors: gradient(range, hex: hex), startPoint: .leading, endPoint: .trailing)
                    .frame(width: width, height: 9).clipShape(Capsule())
                    .overlay(Capsule().stroke(.primary.opacity(0.18))).padding(.horizontal, 8)
                Circle().fill(Color(nsColor: Palette.color(hex)))
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .overlay(Circle().inset(by: -1).stroke(.black.opacity(0.25)))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                    .offset(x: 1 + width * fraction)
            }.frame(height: 20).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                    if drag == nil {
                        // Freeze the axis and retain the grab offset until mouse-up.
                        let x = event.startLocation.x - 8
                        let start = abs(x - width * fraction) <= 8 ? value.wrappedValue
                            : range.lowerBound + x / width * span
                        drag = (range, start)
                    }
                    guard let drag else { return }
                    let target = drag.start + event.translation.width / width * span
                    value.wrappedValue = ThemeDial.level.rounded(min(range.upperBound, max(range.lowerBound, target)))
                }.onEnded { _ in drag = nil })
                .accessibilityHidden(true)
        }.frame(height: 20)
    }

    var body: some View {
        let source = ThemeEdits.Side.lightness(family, in: side.neutrals(base))
        let positions = side[family].positions(family, base: source)
        let levels = family.keys.map { role in
            if let hex = side.colors[role] { return ColorSystem.M.oklch(hex).lightness * 100 }
            return min(100, max(0, positions[role]!))
        }
        let range = drag?.range ?? (fit ? ThemeDial.fittedRange(levels) : 0...100)
        VStack(spacing: 10) {
            HStack {
                Text("Lightness").font(.subheadline.weight(.medium))
                Text(String(format: "%.0f–%.0f", range.lowerBound, range.upperBound))
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Picker("Scale", selection: $fit) {
                    Text("Fit").tag(true)
                    Text("0–100").tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    .help("Fit the scale to these shades or use the full lightness range")
            }.controlSize(.small)
            ForEach(family.displayOrder, id: \.self) { i in
                let role = family.keys[i]
                let hex = colors[role]!
                let level = Binding<Double>(get: { levels[i] }, set: { target in
                    side[family].move(role, to: target, group: family, base: source)
                })
                VStack(spacing: 2) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: Palette.color(hex)))
                            .frame(width: 26, height: 19)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.primary.opacity(0.15)))
                            .help(role + "  " + hex)
                        if side.colors[role] != nil {
                            Text(family.labels[i])
                            Spacer()
                            Text(ThemeDial.level.display(levels[i])).monospacedDigit().foregroundStyle(.secondary)
                            Button("Use group color") { side.colors[role] = nil }.controlSize(.small)
                        } else {
                            PrecisionControl(title: "\(family.labels[i])", value: level, dial: .level, showSlider: false)
                        }
                    }
                    if side.colors[role] == nil {
                        track(level, range: range, hex: hex)
                    }
                }
            }
        }
        Divider()
        PrecisionControl(title: "Group shift", value: edit.shift, dial: .adjustment)
        PrecisionControl(title: "Contrast (%)", value: edit.contrast, dial: .adjustment)
        HStack {
            Text("Relative to " + family.labels[0]).foregroundStyle(.secondary)
            Spacer()
            Button("Reset group") { side[family] = .init() }
                .buttonStyle(.link).disabled(side[family] == .init())
        }.font(.caption)
        ThemeColorRow(name: "Group tint", hex: side[family].tint ?? colors[family.keys[0]]!, override: edit.tint)
    }
}

private struct NeutralEditor: View {
    @Binding var side: ThemeEdits.Side
    let seed: String
    @State private var zone = 1

    private var point: Binding<ThemeEdits.Ramp.Point> {
        let key: WritableKeyPath<ThemeEdits.Ramp, ThemeEdits.Ramp.Point> =
            zone == 0 ? \.shadows : zone == 1 ? \.middle : \.highlights
        return Binding(get: { (side.ramp ?? ThemeEdits.Ramp(seed: seed))[keyPath: key] },
                       set: { side.ramp?[keyPath: key] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Source").foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Theme defaults") { side.ramp = nil }
                    Button("Custom base") { side.ramp = ThemeEdits.Ramp(seed: side.ramp?.seed ?? seed) }
                    Button("Cool shadows, warm highlights") { side.ramp = .splitTone }
                } label: {
                    Text(side.ramp == nil ? "Theme defaults" : "Custom ramp")
                }.fixedSize()
            }
            ThemeColorRow(name: "Base color", hex: side.ramp?.seed ?? seed,
                          override: Binding(get: { side.ramp?.seed }, set: { value in
                              side.ramp = value.map { ThemeEdits.Ramp(seed: $0) }
                          }))
                .help("Picking a base sets the hue and chroma of all three ranges. Reset to restore the theme.")
            if let ramp = side.ramp {
                HStack(spacing: 0) {
                    ForEach(0..<36, id: \.self) { i in
                        let l = 0.075 + Double(i) * 0.026
                        let hex = ramp.color(at: l)
                        Color(nsColor: Palette.color(hex)).help(hex)
                    }
                }.frame(height: 32).clipShape(RoundedRectangle(cornerRadius: 6))
                Picker("Lightness range", selection: $zone) {
                    Text("Shadows").tag(0)
                    Text("Midtones").tag(1)
                    Text("Highlights").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
                VStack(spacing: 8) {
                    PrecisionControl(title: "Hue (°)", value: point.hue, dial: .hue)
                    PrecisionControl(title: "Chroma", value: point.chroma, dial: .chroma)
                    PrecisionControl(title: "Lightness shift", value: point.lift, dial: .lift)
                }.id(zone)
                Text("Choosing a new base resets all three ranges.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

}

/// Keep partial input such as "-" or "0." while valid values preview immediately.
private struct PrecisionControl: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let dial: ThemeDial
    var showSlider = true
    @State private var draft: String?
    @FocusState private var focused: Bool

    private func nudge(_ direction: Int) -> some View {
        let fine = NSEvent.ModifierFlags.option
        return Button {
            draft = nil
            value = dial.nudged(value, direction: direction, fine: NSEvent.modifierFlags.contains(fine))
        } label: {
            Image(icon: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(direction < 0 ? Text("Decrease") : Text("Increase"))
        .accessibilityHint(Text(title))
        .disabled(direction < 0 ? value <= dial.limits.lowerBound : value >= dial.limits.upperBound)
        .help("Hold Option for a tenth of a step")
    }

    var body: some View {
        let input = Binding<String>(
            get: { draft ?? dial.display(value) },
            set: { text in
                draft = text
                if let number = dial.parse(text) { value = number }
            })
        let slider = Binding<Double>(
            get: { dial == .chroma ? (value / dial.limits.upperBound).squareRoot() : value },
            set: { position in
                draft = nil
                value = dial.rounded(dial == .chroma ? position * position * dial.limits.upperBound : position)
            })
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                Spacer()
                if dial == .adjustment && value != 0 {
                    Button { draft = nil; value = 0 } label: { Image(icon: "arrow.uturn.backward") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Reset to zero")
                }
                nudge(-1)
                TextField(title, text: input)
                    .monospacedDigit().multilineTextAlignment(.center).frame(width: 72)
                    .foregroundStyle(draft.map { dial.parse($0) == nil } == true ? Color.red : Color.primary)
                    .focused($focused)
                    .onSubmit { draft = nil; focused = false }
                    .onChange(of: focused) { _, active in if !active { draft = nil } }
                    .onChange(of: value) { _, new in
                        if let draft, dial.parse(draft) != dial.rounded(new) { self.draft = nil }
                    }
                    .help("\(dial.display(dial.limits.lowerBound)) … \(dial.display(dial.limits.upperBound))")
                nudge(1)
            }
            if showSlider {
                Slider(value: slider, in: dial == .chroma ? 0...1 : dial.limits)
                    .labelsHidden().accessibilityLabel(Text(title))
                    .accessibilityValue(Text(dial.display(value)))
            }
        }
    }
}

private struct ThemeColorRow: View {
    let name: String
    let hex: String
    @Binding var override: String?
    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(name).lineLimit(1)
            Spacer()
            if override != nil {
                Button { override = nil } label: { Image(icon: "arrow.uturn.backward") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Restore inherited color")
            }
            TextField(name, text: $input).font(.system(.body, design: .monospaced)).frame(width: 78)
                .focused($focused)
                .onChange(of: input) { _, value in
                    if focused, let valid = ThemeEdits.Side.hex(value), valid != hex { override = valid }
                }
                .onChange(of: focused) { _, active in if !active { input = hex } }
                .onChange(of: hex, initial: true) { _, value in if !focused { input = value } }
            ColorPicker(name, selection: Binding(get: { Color(nsColor: Palette.color(hex)) }, set: { value in
                guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
                let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int((min(1, max(0, $0)) * 255).rounded()) }
                override = String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
            }), supportsOpacity: false).labelsHidden().fixedSize()
        }
    }
}
