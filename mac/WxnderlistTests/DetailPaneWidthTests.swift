import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// Nothing in the open to-do widens its pane, which would move the divider (design feedback, Dec 21:
/// it jumped when the @ suggestions showed). A long name in the @ list or in a pill is cut short.
@MainActor @Suite(.serialized) struct DetailPaneWidthTests {
    final class Fixture {
        let window: NSWindow
        let pane: NSView
        let row = NSView()
        let mentions = MentionList()
        let palette = Palette(WxCore.Appearance(theme: Theme.named("Classic"), mode: .light, fontChoice: "", soundOn: false), systemDark: false)

        init() {
            let list = NSViewController()
            list.view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
            let detail = NSViewController()
            detail.view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 300))
            pane = detail.view
            let split = NSSplitViewController()
            let listItem = NSSplitViewItem(viewController: list)
            listItem.minimumThickness = 360
            let detailItem = NSSplitViewItem(viewController: detail)
            detailItem.minimumThickness = 320
            detailItem.maximumThickness = 460
            detailItem.holdingPriority = .init(260)
            split.addSplitViewItem(listItem)
            split.addSplitViewItem(detailItem)
            // The comment row, and the suggestions above it, as the detail pane lays them out.
            row.translatesAutoresizingMaskIntoConstraints = false
            pane.addSubview(row)
            pane.addSubview(mentions)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 12),
                row.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -12),
                row.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -12),
                row.heightAnchor.constraint(equalToConstant: 28),
                mentions.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                mentions.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor),
                mentions.bottomAnchor.constraint(equalTo: row.topAnchor, constant: -6),
            ])
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = split
            window.setContentSize(NSSize(width: 1000, height: 400))
            window.layoutIfNeeded()
        }

        func offer(_ names: [String]) {
            mentions.show(names.map { MentionList.Name(name: $0) }, palette: palette)
            window.layoutIfNeeded()
        }

        var shown: [MentionList.Row] { mentions.rows.compactMap { $0 as? MentionList.Row } }
    }

    let many = ["Ann Avery", "Ben Bishop (Ann Avery)", "Cleo Castillo", "Dev Dhillon", "Eve Ellison", "Finn Fairbanks"]

    @Test func manyNamesKeepThePaneItsWidth() {
        let f = Fixture()
        let width = f.pane.frame.width
        f.offer(many.map { $0 + " " + String(repeating: "Longname", count: 8) })
        #expect(f.pane.frame.width == width)
        #expect(f.mentions.frame.maxX <= f.row.frame.maxX + 0.5)
        f.offer([])
        #expect(f.pane.frame.width == width)
    }

    @Test func everyNameShowsOnItsOwnLineCutShortWhenLong() {
        let f = Fixture()
        f.offer(many.map { $0 + " " + String(repeating: "Longname", count: 8) })
        let rows = f.shown
        // In the order offered: the best matches first, one above the next.
        #expect(rows.map(\.title) == many.map { "@" + $0 + " " + String(repeating: "Longname", count: 8) })
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $0.frame.minY > $1.frame.minY })
        for row in rows {
            #expect(row.label.frame.maxX <= row.bounds.maxX + 0.5)
            #expect(row.label.frame.width < row.label.intrinsicContentSize.width)
        }
        #expect(f.mentions.frame.width <= MentionList.width + 0.5)
    }

    @Test func aLongNameInThePillKeepsThePaneItsWidth() {
        let f = Fixture()
        let width = f.pane.frame.width
        let palette = Palette(WxCore.Appearance(theme: Theme.named("Classic"), mode: .light, fontChoice: "", soundOn: false), systemDark: false)
        let when = ChipButton(symbol: "calendar"), who = ChipButton(symbol: "person")
        when.set("Tomorrow 12:30", isSet: true, warning: false, palette: palette)
        who.set(String(repeating: "A very long name ", count: 6), isSet: true, warning: false, palette: palette)
        let row = NSStackView()
        row.setViews([when, who], in: .leading)
        row.setClippingResistancePriority(.init(200), for: .horizontal)
        row.translatesAutoresizingMaskIntoConstraints = false
        f.pane.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: f.pane.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(lessThanOrEqualTo: f.pane.trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: f.pane.topAnchor, constant: 12),
        ])
        f.window.layoutIfNeeded()
        #expect(f.pane.frame.width == width)
        #expect(row.frame.maxX <= f.pane.bounds.maxX - 12 + 0.5)
        // The date stays whole; the name gives way ("…"), and the whole pill shows, rounded end and all.
        #expect(who.frame.maxX <= row.bounds.maxX + 0.5)
        #expect(when.frame.width >= when.intrinsicContentSize.width - 0.5)
    }

    @Test func aFewShortNamesAllShow() {
        let f = Fixture()
        f.offer(["Ann", "Ben"])
        #expect(f.shown.count == 2)
    }
}
