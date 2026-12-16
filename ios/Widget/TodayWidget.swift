import AppIntents
import SwiftUI
import WidgetKit
import WxCore

/// Widgets for the iPhone and the Mac (this file is in both projects):
/// - Today: what's due today and overdue, with a box to complete each one;
///   on the Lock Screen as a count, a short list, or a line.
/// - List: a list picked when editing the widget (the Inbox until then): its
///   open to-dos, with a box to complete each one.
/// - Add a To-Do: one tap opens the app ready to type (plus a Control Center
///   button on the iPhone).
/// They read the snapshot the app writes to the app group (WidgetSnapshot);
/// completing goes through WidgetActions.

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: WidgetSnapshot(date: "", items: [
            .init(id: "1", title: "Call mom", list: "Inbox", overdue: false, starred: true),
            .init(id: "2", title: "Pay rent", list: "Home", overdue: true, starred: false),
        ], count: 2))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date(), snapshot: (WidgetSnapshot.load() ?? .empty).on(Store.localDate())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        // The app reloads the widget when to-dos change; refresh after midnight too.
        let tomorrow = Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400))
        // Today's entry now, and tomorrow's from the same snapshot at midnight.
        let snapshot = WidgetSnapshot.load() ?? .empty
        completion(Timeline(entries: [TodayEntry(date: Date(), snapshot: snapshot.on(Store.localDate())),
                                      TodayEntry(date: tomorrow, snapshot: snapshot.on(Store.localDate(tomorrow)))], policy: .after(tomorrow)))
    }
}

/// The box on a row: completes the to-do without opening the app.
struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete To-Do"
    static let isDiscoverable = false

    @Parameter(title: "To-Do") var taskID: String

    init() {}
    init(taskID: String) { self.taskID = taskID }

    func perform() async throws -> some IntentResult {
        await WidgetActions.complete(taskID)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// The account's theme, as the snapshot names it: its colours (light or dark,
/// as the app would draw them now) and font.
struct WidgetLook {
    let colors: ColorSet.Colors
    let design: Font.Design

    init(_ snapshot: WidgetSnapshot, systemDark: Bool) {
        let look = snapshot.look
        colors = look.colors(systemDark: systemDark)
        switch look.font {
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .mono: design = .monospaced
        case .grotesk: design = .default
        }
    }

    /// A role's colour ("#rrggbb" or "rgba(r, g, b, a)").
    static func color(_ css: String) -> Color {
        if css.hasPrefix("#") {
            let c = ColorSystem.M.rgb(css)
            return Color(.sRGB, red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255)
        }
        let parts = css.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else { return .primary }
        return Color(.sRGB, red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, opacity: parts[3])
    }

    var bgBase: Color { Self.color(colors.bgBase) }
    var fgPrimary: Color { Self.color(colors.fgPrimary) }
    var fgSecondary: Color { Self.color(colors.fgSecondary) }
    var buttons: Color { Self.color(colors.buttons) }
    var ribbon: Color { Self.color(colors.ribbon) }
    var fillBase: Color { Self.color(colors.fillBase) }
    var fgDanger: Color { Self.color(colors.fgDanger) }
}

/// The app's checkbox (an open to-do's): a soft rounded square, filled.
struct WidgetCheckbox: View {
    let look: WidgetLook
    var side: CGFloat = 18

    var body: some View {
        RoundedRectangle(cornerRadius: side * 7 / 24, style: .continuous)
            .fill(look.fillBase)
            .frame(width: side, height: side)
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var colorScheme
    let entry: TodayEntry

    var body: some View {
        switch family {
        #if os(iOS)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(entry.snapshot.count)").font(.title2.bold())
                    Text("today").font(.caption2)
                }
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Today · \(entry.snapshot.count)").font(.headline)
                ForEach(Array(entry.snapshot.items.prefix(2)), id: \.id) { Text($0.title).font(.caption).lineLimit(1) }
                if entry.snapshot.items.isEmpty { Text("Nothing due").font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        case .accessoryInline:
            Text(entry.snapshot.count == 0 ? "Nothing due today" : "\(entry.snapshot.count) due today")
                .containerBackground(.clear, for: .widget)
        #endif
        default:
            list
        }
    }

    var list: some View {
        let look = WidgetLook(entry.snapshot, systemDark: colorScheme == .dark)
        let items = entry.snapshot.items.prefix(family == .systemSmall ? 3 : family == .systemMedium ? 4 : 8)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today").font(.headline).foregroundStyle(look.fgPrimary)
                Spacer()
                Text("\(entry.snapshot.count)").font(.headline).foregroundStyle(look.fgSecondary)
            }
            if items.isEmpty {
                Spacer()
                Text("Nothing due today").font(.subheadline).foregroundStyle(look.fgSecondary)
                Spacer()
            } else {
                ForEach(Array(items), id: \.id) { item in
                    HStack(spacing: 8) {
                        Button(intent: CompleteTaskIntent(taskID: item.id)) {
                            WidgetCheckbox(look: look)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Complete \(item.title)")
                        Link(destination: URL(string: "wxnderlist://task/\(item.id)")!) {
                            HStack(spacing: 4) {
                                Text(item.title).font(.subheadline).lineLimit(1).foregroundStyle(item.overdue ? look.fgDanger : look.fgPrimary)
                                Spacer(minLength: 0)
                                if item.starred { Image(systemName: "star.fill").font(.caption2).foregroundStyle(look.ribbon) }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .fontDesign(look.design)
        .containerBackground(look.bgBase, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.myobie.wxnderlist.today", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("What's due today and overdue. Tick a box to complete it.")
        .supportedFamilies(Self.families)
    }

    static var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

// MARK: List

/// A list to pick when editing the List widget: the lists in the snapshot.
struct WidgetListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static let defaultQuery = WidgetListQuery()
    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct WidgetListQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetListEntity] { all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [WidgetListEntity] { all() }
    func defaultResult() async -> WidgetListEntity? { all().first }

    func all() -> [WidgetListEntity] {
        (WidgetSnapshot.load()?.lists ?? []).map { WidgetListEntity(id: $0.id, title: [$0.emoji, $0.title].compactMap { $0 }.joined(separator: " ")) }
    }
}

struct PickListIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Pick a List"
    static let description = IntentDescription("The list the widget shows.")
    @Parameter(title: "List") var list: WidgetListEntity?
    init() {}
}

struct ListEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let listID: String?
}

struct ListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ListEntry {
        ListEntry(date: Date(), snapshot: WidgetSnapshot(date: "", items: [], count: 0, lists: [
            .init(id: "1", title: "Chores", emoji: "🧹", items: [
                .init(id: "1", title: "Dishes", list: "Chores", overdue: false, starred: false),
                .init(id: "2", title: "Laundry", list: "Chores", overdue: false, starred: true),
            ], count: 2),
        ]), listID: "1")
    }

    func snapshot(for configuration: PickListIntent, in context: Context) async -> ListEntry {
        guard let snapshot = WidgetSnapshot.load(), snapshot.lists?.isEmpty == false else { return placeholder(in: context) }
        return ListEntry(date: Date(), snapshot: snapshot.on(Store.localDate()), listID: configuration.list?.id)
    }

    func timeline(for configuration: PickListIntent, in context: Context) async -> Timeline<ListEntry> {
        // The app reloads widgets when to-dos change; after midnight, overdue is worked out again.
        let tomorrow = Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400))
        let snapshot = WidgetSnapshot.load() ?? .empty
        let id = configuration.list?.id
        return Timeline(entries: [ListEntry(date: Date(), snapshot: snapshot.on(Store.localDate()), listID: id),
                                  ListEntry(date: tomorrow, snapshot: snapshot.on(Store.localDate(tomorrow)), listID: id)], policy: .after(tomorrow))
    }
}

struct ListWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var colorScheme
    let entry: ListEntry

    var body: some View {
        let look = WidgetLook(entry.snapshot, systemDark: colorScheme == .dark)
        let list = entry.snapshot.list(entry.listID)
        let items = (list?.items ?? []).prefix(family == .systemSmall ? 3 : family == .systemMedium ? 4 : 8)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let emoji = list?.emoji { Text(emoji).font(.headline) }
                Text(list?.title ?? "No lists yet").font(.headline).foregroundStyle(look.fgPrimary).lineLimit(1)
                Spacer()
                if let list { Text("\(list.count)").font(.headline).foregroundStyle(look.fgSecondary) }
            }
            if items.isEmpty {
                Spacer()
                Text(list == nil ? "Open Wxnderlist to see your lists" : "Nothing to do").font(.subheadline).foregroundStyle(look.fgSecondary)
                Spacer()
            } else {
                ForEach(Array(items), id: \.id) { item in
                    HStack(spacing: 8) {
                        Button(intent: CompleteTaskIntent(taskID: item.id)) {
                            WidgetCheckbox(look: look)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Complete \(item.title)")
                        Link(destination: URL(string: "wxnderlist://task/\(item.id)")!) {
                            HStack(spacing: 4) {
                                Text(item.title).font(.subheadline).lineLimit(1).foregroundStyle(item.overdue ? look.fgDanger : look.fgPrimary)
                                Spacer(minLength: 0)
                                if item.starred { Image(systemName: "star.fill").font(.caption2).foregroundStyle(look.ribbon) }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .fontDesign(look.design)
        .widgetURL(list.flatMap { URL(string: "wxnderlist://list/\($0.id)") })
        .containerBackground(look.bgBase, for: .widget)
    }
}

struct ListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "com.myobie.wxnderlist.list", intent: PickListIntent.self, provider: ListProvider()) { entry in
            ListWidgetView(entry: entry)
        }
        .configurationDisplayName("List")
        .description("A list's to-dos (pick it when you edit the widget). Tick a box to complete one.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// One tap to a new to-do: opens the app with the add field ready.
struct QuickAddWidget: Widget {
    struct Provider: TimelineProvider {
        // The snapshot only for the theme (this widget shows no to-dos).
        func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? .empty) }
        func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) { completion(placeholder(in: context)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
            completion(Timeline(entries: [placeholder(in: context)], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.myobie.wxnderlist.add", provider: Provider()) { entry in
            QuickAddWidgetView(entry: entry)
        }
        .configurationDisplayName("Add a To-Do")
        .description("Opens Wxnderlist ready to type a new to-do.")
        .supportedFamilies([.systemSmall])
    }
}

struct QuickAddWidgetView: View {
    let entry: TodayEntry
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        let look = WidgetLook(entry.snapshot, systemDark: colorScheme == .dark)
        VStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").font(.largeTitle).foregroundStyle(look.buttons)
            Text("Add a To-Do").font(.headline).foregroundStyle(look.fgPrimary)
        }
        .fontDesign(look.design)
        .widgetURL(URL(string: "wxnderlist://add"))
        .containerBackground(look.bgBase, for: .widget)
    }
}

#if os(iOS)
/// Control Center (and the Action button): Add a To-Do.
struct AddToDoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.myobie.wxnderlist.add-control") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "wxnderlist://add")!)) {
                Label("Add a To-Do", systemImage: "plus.circle")
            }
        }
        .displayName("Add a To-Do")
    }
}
#endif

@main
struct WxnderlistWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        ListWidget()
        QuickAddWidget()
        #if os(iOS)
        AddToDoControl()
        #endif
    }
}
