import SwiftUI
import WxCore

/// A list's or folder's icon, drawn from its Lucide outline (`ListIcons`): a 2-unit round stroke on a
/// 24-unit grid, scaled to `size`.
struct ListIconView: View {
    let name: String
    var color: Color
    var size: CGFloat = 22

    var body: some View {
        ListIconShape(name: name)
            .stroke(color, style: StrokeStyle(lineWidth: 2 * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct ListIconShape: Shape {
    let name: String

    nonisolated func path(in rect: CGRect) -> Path {
        guard let icon = ListIcons.icon(named: name) else { return Path() }
        let scale = min(rect.width, rect.height) / 24
        return Self.parse(icon.path).applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: rect.minX, dy: rect.minY)
    }

    /// `M x y`, `L x y`, `C x1 y1 x2 y2 x y` and `Z`, which is all `bin/gen-list-icons` writes.
    nonisolated static func parse(_ d: String) -> Path {
        var path = Path()
        var number = ""
        var command: Character = "M"
        var args: [CGFloat] = []
        func flush() {
            if let v = Double(number) { args.append(CGFloat(v)) }
            number = ""
            func p(_ i: Int) -> CGPoint { CGPoint(x: args[i], y: args[i + 1]) }
            switch command {
            case "M" where args.count == 2: path.move(to: p(0)); args = []
            case "L" where args.count == 2: path.addLine(to: p(0)); args = []
            case "C" where args.count == 6: path.addCurve(to: p(4), control1: p(0), control2: p(2)); args = []
            default: break
            }
        }
        for ch in d {
            if ch.isLetter {
                flush()
                command = ch
                args = []
                if ch == "Z" { path.closeSubpath() }
            } else if ch == " " || ch == "," {
                flush()
            } else {
                number.append(ch)
            }
        }
        flush()
        return path
    }
}

extension Color {
    /// The colour a list or folder was given (`ListIcons.colorKeys`); nil when none.
    static func listColor(_ key: String?) -> Color? {
        guard let hex = ListIcons.hex(forColor: key), hex.count == 7, let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// What the picker is changing: a list, a private folder or a shared folder.
struct LookTarget: Identifiable, Equatable {
    var kind: String  // "list", "private" or "shared"
    var id: String
    var title: String
    var icon: String?
    var color: String?
    /// What the search field starts with.
    var query = ""
}

/// Icon and colour for a list or folder. Every choice is saved at once: a colour stays open (an icon may
/// still be wanted), an icon or "Remove" saves and closes. The search finds icons by English or German words and forgives slips.
struct LookPickerSheet: View {
    @Environment(Session.self) var session
    @Environment(\.dismiss) private var dismiss
    let target: LookTarget
    let save: (_ icon: String?, _ color: String?) -> Void

    @State private var icon: String?
    @State private var color: String?
    @State private var query = ""
    @State private var results: [ListIcons.Icon]

    init(target: LookTarget, save: @escaping (String?, String?) -> Void) {
        self.target = target
        self.save = save
        _icon = State(initialValue: target.icon)
        _color = State(initialValue: target.color)
        _query = State(initialValue: target.query)
        _results = State(initialValue: ListIcons.search(target.query))
    }

    /// A folder's chevron points down while it is open and right while it is closed, as in the sidebar.
    private var folderOpen: Bool { session.openFolders.contains((target.kind == "shared" ? "shared:" : "folder:") + target.id) }

    /// Saves what is chosen now.
    private func commit() { save(icon, color) }
    private let columns = [GridItem(.adaptive(minimum: 52, maximum: 64), spacing: 6)]

    var body: some View {
        let swatch = session.swatch
        let tint = Color.listColor(color) ?? swatch.navIcon
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    preview(tint: tint)
                    colorRow
                    if results.isEmpty {
                        ContentUnavailableView {
                            Label("No icons found", systemImage: "magnifyingglass")
                        } description: {
                            Text("Try another word, in English or German: Haus, cat, Reise, coffee.")
                        }
                        .padding(.top, 24)
                    } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        ForEach(ListIcons.categories, id: \.en) { category in
                            let inCategory = results.filter { $0.category == category.en }
                            Section {
                                grid(inCategory, tint: tint)
                            } header: {
                                Text(ListIcons.german ? category.de : category.en)
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    } else {
                        Text("\(results.count) icons").font(.footnote).foregroundStyle(.secondary)
                        grid(results, tint: tint)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(swatch.bgBase)
            .navigationTitle("Icon and Color")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top, spacing: 0) { searchField }
            .onChange(of: query) { _, q in results = ListIcons.search(q) }
            .sensoryFeedback(.selection, trigger: icon)
            .sensoryFeedback(.selection, trigger: color)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text("Close"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// One field with one clear button. The system search bar added a second cross (cancel) that only left the search.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search icons", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text("Clear search"))
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 44)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16).padding(.bottom, 8)
        .background(session.swatch.bgBase)
    }

    /// The list as it will look in the sidebar, with a way back to nothing.
    private func preview(tint: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.15))
                if let icon { ListIconView(name: icon, color: tint, size: 28) }
                else { Image(systemName: target.kind == "list" ? "list.bullet" : (folderOpen ? "chevron.down" : "chevron.right")).font(target.kind == "list" ? .title3 : .title3.weight(.semibold)).foregroundStyle(tint) }
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.title).font(.headline).lineLimit(1)
                Text(icon.flatMap { ListIcons.icon(named: $0)?.title } ?? String(localized: "No icon"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if icon != nil || color != nil {
                Button("Remove", role: .destructive) { icon = nil; color = nil; commit(); dismiss() }
                    .font(.subheadline).buttonStyle(.bordered)
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.top, 8)
    }

    /// All the colours at once (no sideways scrolling that hides some): "no colour" first.
    private var colorRow: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            swatchButton(key: nil, fill: Color.secondary.opacity(0.25), label: String(localized: "No color"))
            ForEach(ListIcons.colorKeys, id: \.key) { c in
                swatchButton(key: c.key, fill: Color.listColor(c.key) ?? .gray, label: ListIcons.colorName(c.key))
            }
        }
    }

    private func swatchButton(key: String?, fill: Color, label: String) -> some View {
        Button { color = key; commit() } label: {
            ZStack {
                Circle().fill(fill)
                if key == nil { Image(systemName: "slash.circle").foregroundStyle(.secondary) }
                if color == key { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(key == nil ? Color.primary : .white) }
            }
            .frame(width: 32, height: 32)
            .padding(6)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(color == key ? .isSelected : [])
    }

    private func grid(_ icons: [ListIcons.Icon], tint: Color) -> some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(icons, id: \.name) { i in
                Button { icon = i.name; commit(); dismiss() } label: {
                    ListIconView(name: i.name, color: icon == i.name ? tint : .primary, size: 26)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(icon == i.name ? tint.opacity(0.18) : Color.secondary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(icon == i.name ? tint : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(i.title)
                .accessibilityAddTraits(icon == i.name ? .isSelected : [])
            }
        }
    }
}
