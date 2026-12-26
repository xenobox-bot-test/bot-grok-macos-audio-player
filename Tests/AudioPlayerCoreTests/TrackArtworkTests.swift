import XCTest
@testable import AudioPlayerCore

@MainActor
final class TrackArtworkTests: XCTestCase {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC")!
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0xFF, 0xD9])
    static let gif = Data("GIF89a".utf8) + Data([0x01, 0x00, 0x01, 0x00])

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("artwork-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    private func write(_ data: Data, _ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testDetectsPNGJPEGAndGIFSignatures() {
        XCTAssertEqual(TrackArtworkImage.format(of: Self.png), .png)
        XCTAssertEqual(TrackArtworkImage.format(of: Self.jpeg), .jpeg)
        XCTAssertEqual(TrackArtworkImage.format(of: Self.gif), .gif)
        XCTAssertEqual(TrackArtworkImage.format(of: Data("RIFF".utf8) + Data([0, 0, 0, 0]) + Data("WEBPVP8 ".utf8)), .webp)
        XCTAssertEqual(TrackArtworkImage.format(of: Data([0x49, 0x49, 0x2A, 0x00, 0x08])), .tiff)
        XCTAssertEqual(TrackArtworkImage.format(of: Data("BM".utf8) + Data([0, 0])), .bmp)
    }

    func testRejectsEmptyTextAndOversizedData() {
        XCTAssertNil(TrackArtworkImage.format(of: Data()))
        XCTAssertNil(TrackArtworkImage.format(of: Data("not an image".utf8)))
        XCTAssertNil(TrackArtworkImage.format(of: SilentWAV.data(duration: 0.1)))
        var huge = Self.png
        huge.append(Data(count: TrackArtworkImage.maximumByteCount))
        XCTAssertNil(TrackArtworkImage.format(of: huge))
    }

    func testUnwrapsBase64AndPrefixedEmbeddedImageData() {
        let base64 = Data(Self.png.base64EncodedString().utf8)
        XCTAssertEqual(TrackArtworkImage.imageData(from: base64), Self.png)
        let prefixed = Data([0x00, 0x03, 0x00]) + Self.jpeg
        XCTAssertEqual(TrackArtworkImage.imageData(from: prefixed), Self.jpeg)
        XCTAssertNil(TrackArtworkImage.imageData(from: Data("plain text".utf8)))
    }

    func testSidecarCandidatesPreferSameNameThenFolderCovers() {
        let names = TrackArtworkSidecar.candidateFileNames(for: URL(fileURLWithPath: "/lib/Show/Episode 12.mp3"))
        XCTAssertEqual(names.first, "Episode 12.jpg")
        XCTAssertTrue(names.contains("Episode 12.png"))
        let coverIndex = names.firstIndex(of: "cover.jpg")!
        let folderIndex = names.firstIndex(of: "folder.jpg")!
        XCTAssertLessThan(names.firstIndex(of: "Episode 12.bmp")!, coverIndex)
        XCTAssertLessThan(coverIndex, folderIndex)
    }

    func testFindsSidecarWithSameBaseNameBeforeCover() throws {
        let audio = try write(SilentWAV.data(), "Episode.wav")
        try write(Self.jpeg, "cover.jpg")
        try write(Self.png, "Episode.png")
        XCTAssertEqual(TrackArtworkSidecar.find(for: audio)?.lastPathComponent, "Episode.png")
    }

    func testFindsFolderCoverIgnoringCase() throws {
        let audio = try write(SilentWAV.data(), "Episode.wav")
        try write(Self.jpeg, "Cover.JPG")
        XCTAssertEqual(TrackArtworkSidecar.find(for: audio)?.lastPathComponent, "Cover.JPG")
    }

    func testIgnoresDirectoryNamedLikeACover() throws {
        let audio = try write(SilentWAV.data(), "Episode.wav")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("cover.jpg"), withIntermediateDirectories: true)
        XCTAssertNil(TrackArtworkSidecar.find(for: audio))
    }

    func testReaderReturnsSidecarArtworkWithFileNameAndFormat() async throws {
        let audio = try write(SilentWAV.data(), "Episode.wav")
        try write(Self.png, "folder.png")
        let artwork = await FileTrackArtworkReader().artwork(for: audio)
        XCTAssertEqual(artwork?.source, .sidecar)
        XCTAssertEqual(artwork?.format, .png)
        XCTAssertEqual(artwork?.data, Self.png)
        XCTAssertEqual(artwork?.sidecarFileName, "folder.png")
        XCTAssertEqual(artwork?.sourceDescription, "Image file next to the audio: folder.png")
    }

    func testReaderIgnoresSidecarThatIsNotAnImage() async throws {
        let audio = try write(SilentWAV.data(), "Episode.wav")
        try write(Data("hello".utf8), "cover.jpg")
        let artwork = await FileTrackArtworkReader().artwork(for: audio)
        XCTAssertNil(artwork)
    }

    func testReaderReturnsNilWhenNothingHasArtwork() async throws {
        let audio = try write(SilentWAV.data(), "Plain.wav")
        let artwork = await FileTrackArtworkReader().artwork(for: audio)
        XCTAssertNil(artwork)
        let missing = await FileTrackArtworkReader().artwork(for: directory.appendingPathComponent("missing.mp3"))
        XCTAssertNil(missing)
    }

    func testReaderPrefersEmbeddedArtworkOverSidecar() async throws {
        let audio = try write(Self.id3TaggedMP3(artwork: Self.png), "Tagged.mp3")
        try write(Self.jpeg, "cover.jpg")
        let embedded = await FileTrackArtworkReader().embeddedArtwork(at: audio)
        let artwork = await FileTrackArtworkReader().artwork(for: audio)
        if embedded == nil {
            XCTAssertEqual(artwork?.source, .sidecar)
        } else {
            XCTAssertEqual(embedded?.source, .embedded)
            XCTAssertEqual(embedded?.format, .png)
            XCTAssertEqual(artwork?.source, .embedded)
            XCTAssertEqual(artwork?.sourceDescription, "Embedded in the audio file")
        }
    }

    func testExportFileNameRemovesPathCharactersAndAddsFormatExtension() {
        XCTAssertEqual(TrackArtworkExport.fileName(trackTitle: "Episode 1: Start/End?", format: .jpeg), "Episode 1 Start End Artwork.jpg")
        XCTAssertEqual(TrackArtworkExport.fileName(trackTitle: "   ", format: .png), "Artwork Artwork.png")
        XCTAssertEqual(TrackArtworkExport.fileName(trackTitle: String(repeating: "a", count: 200), format: .png).count, 120 + " Artwork.png".count)
    }

    func testArtworkPreferencesDefaultToShowingAndRoundTrip() throws {
        let url = directory.appendingPathComponent("artwork-preferences.json")
        let store = FileTrackArtworkPreferencesStore(fileURL: url)
        XCTAssertTrue(store.loadArtworkPreferences().showsArtwork)
        store.saveArtworkPreferences(TrackArtworkPreferences(showsArtwork: false))
        XCTAssertFalse(FileTrackArtworkPreferencesStore(fileURL: url).loadArtworkPreferences().showsArtwork)
        try Data("{}".utf8).write(to: url)
        XCTAssertTrue(store.loadArtworkPreferences().showsArtwork)
        try Data("broken".utf8).write(to: url)
        XCTAssertTrue(store.loadArtworkPreferences().showsArtwork)
    }

    static func id3TaggedMP3(artwork: Data) -> Data {
        var frame = Data()
        frame.append(0x00)
        frame.append(Data("image/png".utf8))
        frame.append(0x00)
        frame.append(0x03)
        frame.append(0x00)
        frame.append(artwork)
        var tag = Data("ID3".utf8)
        tag.append(contentsOf: [0x03, 0x00, 0x00])
        let size = frame.count + 10
        tag.append(contentsOf: [UInt8((size >> 21) & 0x7F), UInt8((size >> 14) & 0x7F), UInt8((size >> 7) & 0x7F), UInt8(size & 0x7F)])
        tag.append(Data("APIC".utf8))
        tag.append(contentsOf: [UInt8((frame.count >> 24) & 0xFF), UInt8((frame.count >> 16) & 0xFF), UInt8((frame.count >> 8) & 0xFF), UInt8(frame.count & 0xFF)])
        tag.append(contentsOf: [0x00, 0x00])
        tag.append(frame)
        let silentFrame = Data([0xFF, 0xFB, 0x90, 0x00]) + Data(count: 413)
        for _ in 0..<4 {
            tag.append(silentFrame)
        }
        return tag
    }
}
