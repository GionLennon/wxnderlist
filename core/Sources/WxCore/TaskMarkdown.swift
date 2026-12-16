import Foundation

/// To-dos as a Markdown task list, for copying several at once: `- [ ] title` for an
/// open one, `- [x] title` for a completed one, each one's subtasks indented under it.
/// Anyone who wants more (dates, notes, pages) exports the list instead.
public enum TaskMarkdown {
    public struct Item: Equatable, Sendable {
        public var title: String
        public var completed: Bool
        public var subtasks: [Item]

        public init(title: String, completed: Bool, subtasks: [Item] = []) {
            self.title = title
            self.completed = completed
            self.subtasks = subtasks
        }
    }

    public static func text(_ items: [Item]) -> String {
        var lines: [String] = []
        func add(_ item: Item, depth: Int) {
            lines.append(String(repeating: "  ", count: depth) + "- [\(item.completed ? "x" : " ")] " + item.title)
            for s in item.subtasks { add(s, depth: depth + 1) }
        }
        for item in items { add(item, depth: 0) }
        return lines.joined(separator: "\n")
    }

    /// A pasted line's title, without what makes it a list item: a bullet ("-", "*", "•"),
    /// a Markdown checkbox ("[ ]", "[x]") or a box character ("☐", "☑"). Nil for a blank line.
    public static func title(fromLine line: String) -> String? {
        var rest = Substring(line.trimmingCharacters(in: .whitespaces))
        if let first = rest.first, "-*•".contains(first) { rest = rest.dropFirst().drop(while: { $0 == " " }) }
        for box in ["[ ]", "[x]", "[X]", "☐", "☑"] where rest.hasPrefix(box) {
            rest = rest.dropFirst(box.count).drop(while: { $0 == " " })
            break
        }
        let title = rest.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }
}

extension Store {
    /// The to-dos (in the order given) as a Markdown task list with their subtasks.
    public func markdown(forTasks tasks: [TaskRecord]) throws -> String {
        try TaskMarkdown.text(tasks.map { t in
            TaskMarkdown.Item(title: t.title, completed: t.completed,
                              subtasks: try subtasks(forTask: t.id).map { TaskMarkdown.Item(title: $0.title, completed: $0.completed) })
        })
    }
}
