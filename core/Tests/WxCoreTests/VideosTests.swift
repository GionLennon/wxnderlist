import Testing
@testable import WxCore

@Suite struct VideosTests {
    @Test func videosByContentType() {
        #expect(Videos.isVideo(contentType: "video/quicktime", name: "Screen Recording.mov"))
        #expect(Videos.isVideo(contentType: "video/mp4", name: "clip"))
        #expect(Videos.isVideo(contentType: "VIDEO/MP4", name: "clip.bin"))
    }

    @Test func videosSentAsBytesByTheirEnding() {
        #expect(Videos.isVideo(contentType: "application/octet-stream", name: "clip.MOV"))
        #expect(Videos.isVideo(contentType: "", name: "clip.m4v"))
        #expect(!Videos.isVideo(contentType: "application/octet-stream", name: "notes.txt"))
    }

    @Test func otherFilesAreNot() {
        #expect(!Videos.isVideo(contentType: "image/png", name: "shot.png"))
        // A typed file isn't second-guessed by its name.
        #expect(!Videos.isVideo(contentType: "application/pdf", name: "slides.mov"))
        #expect(!Videos.isVideo(contentType: "audio/mpeg", name: "song.mp3"))
    }

    @Test func lengths() {
        #expect(Videos.lengthLabel(seconds: 7.2) == "0:07")
        #expect(Videos.lengthLabel(seconds: 59.6) == "1:00")
        #expect(Videos.lengthLabel(seconds: 272) == "4:32")
        #expect(Videos.lengthLabel(seconds: 3723) == "1:02:03")
        #expect(Videos.lengthLabel(seconds: 0.2) == nil)
        #expect(Videos.lengthLabel(seconds: .nan) == nil)
        #expect(Videos.lengthLabel(seconds: .infinity) == nil)
    }
}
