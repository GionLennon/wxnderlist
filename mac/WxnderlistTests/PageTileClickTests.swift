import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// What a click on a page's tile does (PageEditor.clickAction), without a window: a link tile
/// opens from anywhere on its picture, whether it has a preview or only the globe and address.
@MainActor @Suite struct PageTileClickTests {
    let palette = Palette(WxCore.Appearance(theme: Theme.named("Classic"), mode: .light, fontChoice: "", soundOn: false), systemDark: false)
    // A tile 500 across, as the page lays it out (flipped: y grows down).
    let rect = NSRect(x: 20, y: 100, width: 500, height: PageEmbedDrawing.height(EmbedLook(kind: .link, title: "", completed: false, symbol: "", tile: true), width: 500, palette: Palette(WxCore.Appearance(theme: Theme.named("Classic"), mode: .light, fontChoice: "", soundOn: false), systemDark: false)))

    func action(_ look: EmbedLook, _ point: NSPoint, playable: Bool = false) -> PageEditor.ClickAction {
        PageEditor.clickAction(look, at: point, x: point.x - rect.minX, rect: rect, playable: playable, palette: palette)
    }

    var pictureRight: NSPoint { NSPoint(x: rect.maxX - 40, y: PageEmbedDrawing.tileBox(in: rect).midY) }
    var nameLineRight: NSPoint { NSPoint(x: rect.maxX - 40, y: PageEmbedDrawing.tileBox(in: rect).maxY + PageEmbedDrawing.tileNameGap + 4) }

    @Test func aLinkWithoutAPreviewOpensFromAnywhereOnItsPicture() {
        // A PR link: a short name, no picture (the globe and its address).
        let link = EmbedLook(kind: .link, title: "Grout colours", detail: "example.com/grout", completed: false, symbol: "link", tile: true)
        #expect(action(link, pictureRight) == .open)
        #expect(action(link, NSPoint(x: rect.minX + 8, y: PageEmbedDrawing.tileBox(in: rect).minY + 4)) == .open)
        // Its name opens it; past the name, under the picture, selects it.
        #expect(action(link, NSPoint(x: rect.minX + PageEmbedDrawing.textStart + 4, y: nameLineRight.y)) == .open)
        #expect(action(link, nameLineRight) == .select)
    }

    @Test func aFileTileStillQuickLooksFromItsNameAndAVideoPlaysFromItsPicture() {
        let file = EmbedLook(kind: .file, title: "a.pdf", detail: "2 KB", completed: false, symbol: "doc", tile: true)
        #expect(action(file, pictureRight) == .select)
        #expect(action(file, NSPoint(x: rect.minX + PageEmbedDrawing.textStart + 4, y: nameLineRight.y)) == .quickLook)
        var video = file
        video.video = true
        #expect(action(video, pictureRight, playable: true) == .play)
        #expect(action(video, pictureRight, playable: false) == .select)
    }
}
