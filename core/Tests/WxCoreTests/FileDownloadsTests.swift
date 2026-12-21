import Testing
@testable import WxCore

/// Download in a to-do's ⋯: for the files that have finished uploading.
struct FileDownloadsTests {
    func file(_ id: String, _ state: String) -> FileRecord {
        FileRecord(id: id, revision: 1, taskID: "t", listID: "l", uploaderID: "u", name: "\(id).png", contentType: "image/png", byteSize: 1, state: state)
    }

    @Test func theWordsSayHowMany() {
        #expect(FileDownloads.menuTitle([]) == nil)
        #expect(FileDownloads.menuTitle([file("a", "ready")]) == "Download")
        #expect(FileDownloads.menuTitle([file("a", "ready"), file("b", "ready")]) == "Download All")
    }

    @Test func aFileStillUploadingIsLeftOut() {
        let files = [file("a", "ready"), file("b", "pending")]
        #expect(FileDownloads.ready(files).map(\.id) == ["a"])
        #expect(FileDownloads.menuTitle(files) == "Download")
        #expect(FileDownloads.menuTitle([file("b", "pending")]) == nil)
    }
}
