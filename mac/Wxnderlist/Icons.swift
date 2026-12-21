import AppKit
import SwiftUI
import WxCore

extension NSImage {
    /// Our own drawing for an SF Symbol name (`WxIcon`): an SVG drawn 20 by 20, in the view's tint. `pointSize`
    /// is the size Apple's symbol had there: from 9 to 12 the drawing is 16, from 13 to 16 it's 20, so icons near each other match;
    /// others are half again their points. Where we have no
    /// drawing it's Apple's symbol, as before. `side` sets the drawing's size outright (16 in menus). `color` paints it (in text and custom drawing, where nothing tints it).
    static func icon(_ symbol: String, _ description: String? = nil, pointSize: CGFloat? = nil, weight: NSFont.Weight = .regular,
                     color: NSColor? = nil, side: CGFloat? = nil, smartList: Bool = false) -> NSImage? {
        let box = side ?? pointSize.map { 9...12 ~= $0 ? 16 : 13...16 ~= $0 ? 20 : ($0 * 0.75).rounded() * 2 } ?? 20
        let asset = smartList ? WxIcon.smartListAsset(symbol) : WxIcon.asset(symbol, side: box)
        guard let asset, let drawn = NSImage(named: asset)?.copy() as? NSImage else {
            var config = NSImage.SymbolConfiguration(pointSize: pointSize ?? 13, weight: weight)
            if let color { config = config.applying(.init(paletteColors: [color])) }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
            return pointSize == nil && color == nil ? image : image?.withSymbolConfiguration(config)
        }
        drawn.size = NSSize(width: box, height: box)
        drawn.accessibilityDescription = description
        guard let color else { drawn.isTemplate = true; return drawn }
        let painted = NSImage(size: drawn.size, flipped: false) { rect in
            drawn.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        painted.accessibilityDescription = description
        return painted
    }

    /// An icon for the Settings window's tabs, 24 square. macOS stretches a tab's picture to 32, so the drawing
    /// sits in the middle of one that size already.
    static func settingsTab(_ symbol: String, _ description: String) -> NSImage? {
        guard let drawn = icon(symbol, side: 24) else { return nil }
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { _ in
            drawn.draw(in: NSRect(x: 4, y: 4, width: 24, height: 24))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }
}

extension NSAttributedString {
    /// One icon as text, `side` square, centred on the capitals of `font`.
    /// `tuck`: how much of the box's clear edge to leave out on the left; on the right 1 less, the gap to what follows.
    static func icon(_ symbol: String, font: NSFont, color: NSColor, side: CGFloat, tuck: CGFloat = 0) -> NSAttributedString {
        let mark = NSTextAttachment()
        let image = NSImage.icon(symbol, color: color, side: side)
        let size = NSSize(width: tuck == 0 ? side : side - 2 * tuck + 1, height: side)
        mark.image = tuck == 0 ? image : NSImage(size: size, flipped: false) { _ in
            image?.draw(in: NSRect(x: -tuck, y: 0, width: side, height: side))
            return true
        }
        mark.bounds = NSRect(origin: NSPoint(x: 0, y: (font.capHeight - side) / 2), size: size)
        return NSAttributedString(attachment: mark)
    }

    /// A shortcut's words with its keys (⌘ ⇧ ⌥ ⌃ ↩ ⌫) as our own drawings, `side` square, centred on the capitals.
    static func keys(_ words: String, font: NSFont, color: NSColor, side: CGFloat = 16, tuck: CGFloat = 0) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for character in words {
            if let symbol = WxIcon.key[character] {
                out.append(.icon(symbol, font: font, color: color, side: side, tuck: tuck))
            } else {
                out.append(NSAttributedString(string: String(character)))
            }
        }
        out.addAttributes([.font: font, .foregroundColor: color], range: NSRange(location: 0, length: out.length))
        return out
    }
}

extension Image {
    /// The same in a SwiftUI sheet, 16 square, in the text colour.
    init(icon symbol: String) { self.init(nsImage: NSImage.icon(symbol, side: 16) ?? NSImage()) }
}
