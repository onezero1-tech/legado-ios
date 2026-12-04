import Foundation
import Testing
@testable import LegadoCore

private struct VideoMockTransport: HTTPTransport {
    let pages: [String: String]

    func data(for request: URLRequest) async throws -> HTTPResponse {
        let url = try #require(request.url)
        let body = try #require(pages[url.absoluteString], "缺少 mock 页面：\(url.absoluteString)")
        return .init(data: Data(body.utf8), statusCode: 200, headers: [:], finalURL: url)
    }
}

struct VideoSourceTests {
    // MARK: - Packages.org.jsoup 桥接

    @Test func jsoupBridgeParsesListsAttributesAndText() async {
        let base = "https://video.example.test"
        let transport = VideoMockTransport(pages: [base + "/page":
            "<h1>标题</h1><ul class='list'><li data-u='/anime/1'>第一集</li><li data-u='/anime/2'>第二集</li></ul>"])
        var source = BookSource(bookSourceUrl: base, bookSourceName: "视频源")
        var rules = ContentRule()
        rules.content = """
        @js:
        (function(){
          var d = Packages.org.jsoup.Jsoup.parse(String(result));
          var lis = d.select('ul.list > li');
          var out = [];
          for (var i = 0; i < lis.size(); i++) {
            out.push(lis.get(i).attr('data-u') + '|' + lis.get(i).text());
          }
          var h = d.select('h1').first();
          return out.join(';') + '#' + (h ? h.text() : 'none') + '#' + h.tagName();
        })()
        """
        source.ruleContent = rules
        let book = Book(bookUrl: base + "/book", name: "番剧", origin: base)
        let chapter = BookChapter(url: base + "/page", title: "播放页", bookUrl: book.bookUrl, index: 0)

        let report = await NetworkBookService(transport: transport).loadContent(book: book, chapter: chapter, source: source)

        #expect(report.diagnostics.isEmpty)
        #expect(report.content == "/anime/1|第一集;/anime/2|第二集#标题#h1")
    }

    @Test func jsoupBridgeAttrMissingReturnsEmptyString() async {
        let base = "https://video.example.test"
        let transport = VideoMockTransport(pages: [base + "/page": "<p>正文</p>"])
        var source = BookSource(bookSourceUrl: base, bookSourceName: "视频源")
        var rules = ContentRule()
        rules.content = "@js:Packages.org.jsoup.Jsoup.parse(String(result)).select('p').first().attr('title') + '|' + Packages.org.jsoup.Jsoup.parseBodyFragment('<b>加粗</b>').select('b').text()"
        source.ruleContent = rules
        let book = Book(bookUrl: base + "/book", name: "番剧", origin: base)
        let chapter = BookChapter(url: base + "/page", title: "播放页", bookUrl: book.bookUrl, index: 0)

        let report = await NetworkBookService(transport: transport).loadContent(book: book, chapter: chapter, source: source)

        #expect(report.diagnostics.isEmpty)
        #expect(report.content == "|加粗")
    }

    // MARK: - java.post

    @Test func javaPostReportsFailureAsCodeZeroInsteadOfThrowing() async {
        let base = "https://video.example.test"
        let transport = VideoMockTransport(pages: [base + "/page": "<p>正文</p>"])
        var source = BookSource(bookSourceUrl: base, bookSourceName: "视频源")
        var rules = ContentRule()
        rules.content = "@js:(function(){ try { var r = java.post('ftp://invalid.test/x', 'a=1', {}); return String(r.code()); } catch (e) { return 'throw'; } })()"
        source.ruleContent = rules
        let book = Book(bookUrl: base + "/book", name: "番剧", origin: base)
        let chapter = BookChapter(url: base + "/page", title: "播放页", bookUrl: book.bookUrl, index: 0)

        let report = await NetworkBookService(transport: transport).loadContent(book: book, chapter: chapter, source: source)

        #expect(report.diagnostics.isEmpty)
        #expect(report.content == "0")
    }

    // MARK: - 视频源正文管线

    @Test func videoSourceContentKeepsBareStreamURLIntact() async {
        let base = "https://video.example.test"
        let stream = "https://cdn.example.test/v/ep1.m3u8?t=1&sign=abc#.mp4"
        let transport = VideoMockTransport(pages: [base + "/play": "<html><body>播放页</body></html>"])
        var source = BookSource(bookSourceUrl: base, bookSourceName: "视频源")
        source.bookSourceType = 4
        var rules = ContentRule()
        rules.content = "@js:'\(stream)'"
        source.ruleContent = rules
        let book = Book(bookUrl: base + "/book", name: "番剧", origin: base)
        let chapter = BookChapter(url: base + "/play", title: "第一集", bookUrl: book.bookUrl, index: 0)

        let report = await NetworkBookService(transport: transport).loadContent(book: book, chapter: chapter, source: source)

        #expect(report.diagnostics.isEmpty)
        #expect(report.content == stream)
    }

    // MARK: - 播放地址提取

    @Test func mediaURLExtraction() {
        #expect(ChapterMediaParser.mediaURL(in: "https://a.test/v.m3u8") == "https://a.test/v.m3u8")
        #expect(ChapterMediaParser.mediaURL(in: "https://a.test/v.mp4#.mp4") == "https://a.test/v.mp4#.mp4")
        #expect(ChapterMediaParser.mediaURL(in: "提示文本\nhttps://a.test/v.mp4") == "https://a.test/v.mp4")
        #expect(ChapterMediaParser.mediaURL(in: "  https://a.test/v.mp4  ") == "https://a.test/v.mp4")
        #expect(ChapterMediaParser.mediaURL(in: "⚠ 播放器解析繁忙") == nil)
        #expect(ChapterMediaParser.mediaURL(in: "ftp://a.test/v.mp4") == nil)
        #expect(ChapterMediaParser.mediaURL(in: "") == nil)
        #expect(ChapterMediaParser.isSupportedMediaAddress("https://a.test/v.m3u8"))
        #expect(ChapterMediaParser.isSupportedMediaAddress("https://a.test/sig?x=1&y=2"))
        #expect(ChapterMediaParser.isSupportedMediaAddress("https://a.test/"))
        #expect(!ChapterMediaParser.isSupportedMediaAddress("https://a.test/page.html"))
    }
}
