import Testing
@testable import WxCore

/// "/" in a list's add field: the choices narrow as you type, and go once the word is done.
@Suite struct AddSlashTests {
    @Test func theChoicesNarrowAsYouType() {
        #expect(AddSlash.matching("/") == AddSlash.allCases)
        #expect(AddSlash.matching("/p") == [.page, .photo, .camera])  // "Take Photo"
        #expect(AddSlash.matching("/pa") == [.page])
        #expect(AddSlash.matching("/PAGE") == [.page])
        #expect(AddSlash.matching("/to") == [.todo])
        #expect(AddSlash.matching("/take") == [.camera])
        #expect(AddSlash.matching("/to-do") == [.todo])
        #expect(AddSlash.matching("/zebra") == [])
    }

    @Test func aSpaceOrOtherWordsHideTheList() {
        #expect(AddSlash.matching("") == nil)
        #expect(AddSlash.matching("page") == nil)
        #expect(AddSlash.matching("/page ") == nil)
        #expect(AddSlash.matching("/page Packing list") == nil)
        #expect(AddSlash.matching("/2026") == nil)
    }

    @Test func onlyWhatTheDeviceOffers() {
        #expect(AddSlash.matching("/", among: [.todo, .page, .file]) == [.todo, .page, .file])
        #expect(AddSlash.matching("/ca", among: [.todo, .page, .file]) == [])
    }

    /// A choice that goes on in the field leaves a command `MixedAdd` reads.
    @Test func whatAChoiceLeavesIsACommand() {
        #expect(MixedAdd.parse(AddSlash.page.typed + "Packing list", dates: .tapped(nil)).kind == .page)
        #expect(MixedAdd.parse(AddSlash.todo.typed + "https://example.com", dates: .tapped(nil)).kind == .todo)
        #expect(AddSlash.photo.typed.isEmpty)
    }
}
