import Foundation
import Testing
import LegadoCore
@testable import LegadoAppModels

private struct StubVideoLoader: ChapterContentLoading {
    let report: ChapterContentReport

    func loadContent(book: Book, chapter: BookChapter, source: BookSource,
                     nextChapterURL: String?, maxPages: Int) async -> ChapterContentReport {
        report
    }
}

@MainActor
struct VideoReaderTests {
    private func makeReader(sourceType: Int, content: String) throws -> (ReaderViewModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var source = BookSource(bookSourceUrl: "https://video.fixture.test", bookSourceName: "视频源")
        source.bookSourceType = sourceType
        let book = Book(bookUrl: "book", name: "番剧", origin: source.id)
        let chapters = [BookChapter(url: "ep1", title: "第一集", bookUrl: book.bookUrl, index: 0)]
        let loader = StubVideoLoader(report: .init(content: content))
        let reader = ReaderViewModel(book: book, chapters: chapters, initialIndex: 0, source: source,
                                     service: loader, cache: .init(directory: dir))
        return (reader, dir)
    }

    @Test func videoSourceChapterExposesStreamURL() async throws {
        let (reader, dir) = try makeReader(sourceType: 4, content: "https://cdn.fixture.test/ep1.m3u8?t=1#.mp4")
        defer { try? FileManager.default.removeItem(at: dir) }
        await reader.load(rules: [], prefetchNextChapter: false)
        #expect(reader.hasVideoContent)
        #expect(reader.videoURL == "https://cdn.fixture.test/ep1.m3u8?t=1#.mp4")
        #expect(!reader.hasImageContent)
    }

    @Test func videoSourceFailureMessageStaysOnFailureDisplay() async throws {
        let (reader, dir) = try makeReader(sourceType: 4, content: "⚠ 播放器解析繁忙（已重试 3 次），请稍后重试")
        defer { try? FileManager.default.removeItem(at: dir) }
        await reader.load(rules: [], prefetchNextChapter: false)
        #expect(!reader.hasVideoContent)
        #expect(reader.videoURL == nil)
    }

    @Test func textSourceNeverTreatsURLContentAsVideo() async throws {
        let (reader, dir) = try makeReader(sourceType: 0, content: "https://cdn.fixture.test/ep1.m3u8")
        defer { try? FileManager.default.removeItem(at: dir) }
        await reader.load(rules: [], prefetchNextChapter: false)
        #expect(!reader.hasVideoContent)
        #expect(reader.videoURL == nil)
    }
}
