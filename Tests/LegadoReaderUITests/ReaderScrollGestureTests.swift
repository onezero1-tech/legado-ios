import XCTest
import UIKit
import Vision

@MainActor
final class ReaderScrollGestureTests: XCTestCase {
    func testSystemSpeechContinuesAcrossChaptersWhileReaderIsInBackground() async throws {
        try await exerciseBackgroundSpeech(engine: "", byPage: false)
    }

    func testPausedSpeechCanResumeAndStopFromReaderToolbar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiDemo", "-uiDemoReader", "-uiDemoReaderMenu", "-uiScrollRegression",
            "-pageAnim", "0", "-clickActionMiddleRight", "13", "-readAloudByPage", "NO",
            "-ttsFollowSys", "NO", "-ttsSpeechRate", "3", "-ttsTimer", "0", "-appTtsEngine", ""
        ]
        app.launch()
        let reader = app.textViews["reader.text"]
        let start = app.buttons["朗读"]
        let stop = app.buttons["停止"]
        let resume = app.buttons["继续朗读"]
        XCTAssertTrue(reader.waitForExistence(timeout: 15))
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))

        let center = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        center.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.isHittable)
        resume.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: resume)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(stop.isHittable)
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    func testOfflineSpeechContinuesAcrossChaptersWhileReaderIsInBackground() async throws {
        guard ProcessInfo.processInfo.environment["LEGADO_TEST_MELO_TTS"] == "1" else {
            throw XCTSkip("Install the MeloTTS model in the test app and set LEGADO_TEST_MELO_TTS=1")
        }
        try await exerciseBackgroundSpeech(engine: "builtin:melo", byPage: true)
    }

    func testSpeechChapterTimerStopsAfterTwoChapters() throws {
        let app = launchShortChapterReader(chapterTimer: 2)
        let reader = app.textViews["reader.text"]
        app.buttons["朗读"].tap()
        let readingSecondChapter = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (reader.value as? String ?? "").contains("第22章") && app.buttons["停止"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [readingSecondChapter], timeout: 20), .completed)
        XCTAssertTrue(app.buttons["朗读"].waitForExistence(timeout: 15))
        XCTAssertTrue((reader.value as? String ?? "").contains("第22章"))
    }

    private func launchShortChapterReader(engine: String = "", byPage: Bool = false, chapterTimer: Int = 0) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiDemo", "-uiDemoReader", "-uiDemoReaderMenu", "-uiScrollRegression", "-uiShortChapters",
            "-pageAnim", "0", "-readAloudByPage", byPage ? "YES" : "NO", "-ttsFollowSys", "NO", "-ttsSpeechRate", "5",
            "-ttsChapterTimer", String(chapterTimer), "-ttsTimer", "0", "-appTtsEngine", engine
        ]
        app.launch()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 15))
        XCTAssertTrue((body.value as? String ?? "").contains("第21章"))
        return app
    }

    private func exerciseBackgroundSpeech(engine: String, byPage: Bool) async throws {
        let app = launchShortChapterReader(engine: engine, byPage: byPage)
        let body = app.textViews["reader.text"]
        if !engine.isEmpty {
            app.buttons["设置"].tap()
            let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "全局朗读引擎")).firstMatch
            for _ in 0..<10 where !picker.isHittable { app.swipeUp() }
            XCTAssertTrue(picker.isHittable)
            XCTAssertTrue("\(picker.label) \(picker.value ?? "")".contains("MeloTTS"))
            app.buttons["完成"].tap()
            body.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4)).tap()
        }
        app.buttons["朗读"].tap()
        XCTAssertTrue(app.buttons["停止"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        // Offline speech also has to initialize the model and synthesize each new chapter.
        try await Task.sleep(nanoseconds: engine.isEmpty ? 15_000_000_000 : 40_000_000_000)
        app.activate()
        let text = try XCTUnwrap(body.value as? String)
        let chapter = try XCTUnwrap((21...80).first { text.contains("第\($0)章") })
        XCTContext.runActivity(named: "Reader returned at chapter \(chapter)") { _ in
            XCTAssertGreaterThanOrEqual(chapter, 23, "Playback must advance more than once before the reader returns")
        }
        let stop = app.buttons["停止"]
        XCTAssertTrue(stop.waitForExistence(timeout: 3))
        stop.tap()
        XCTAssertTrue(app.buttons["朗读"].waitForExistence(timeout: 3))
    }

    func testLocalLibraryBackupCanExportAndRestoreFromFiles() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-uiDemoOtherSettings"]
        app.launch()
        let entry = app.buttons["本机书库备份"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        app.buttons["导出书库备份"].tap()
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "存储", "保存"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        if !save.isEnabled {
            let local = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["我的iPhone", "我的 iPhone", "On My iPhone"])).firstMatch
            XCTAssertTrue(local.waitForExistence(timeout: 5))
            local.tap()
            if !save.isEnabled {
                let folder = app.staticTexts["书源导入测试"].firstMatch
                XCTAssertTrue(folder.waitForExistence(timeout: 5))
                folder.tap()
            }
        }
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts["备份已导出"].waitForExistence(timeout: 10))
        app.buttons["选择备份文件"].tap()
        openImportFixtureFolder(in: app)
        let file = app.collectionViews["File View"].cells.matching(NSPredicate(format: "label BEGINSWITH %@", "Reader-Library")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 8))
        XCTAssertTrue(file.isEnabled)
        file.tap()
        let confirm = app.buttons["合并到当前书库"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "书籍 1 本")).firstMatch.exists)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["书库已恢复"].waitForExistence(timeout: 10))
    }

    func testLibrarySearchAndDownloadScreensOpenFromShelf() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-defaultHomePage", "bookshelf"]
        app.launch()
        let more = app.buttons["更多"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        app.buttons["书架正文搜索"].tap()
        XCTAssertTrue(app.navigationBars["书架正文搜索"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        more.tap()
        app.buttons["整书离线"].tap()
        XCTAssertTrue(app.navigationBars["整书离线"].waitForExistence(timeout: 8))
        app.buttons["选择要下载的书"].tap()
        XCTAssertTrue(app.navigationBars["选择书籍"].waitForExistence(timeout: 8))
    }

    func testComicImagesLoadInOrderAndFailedImageCanRetry() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiComicRegression", "-pageAnim", "3", "-themeMode", "1"]
        app.launchEnvironment["COMIC_TEST_BASE_URL"] = "http://127.0.0.1:18089"
        app.launch()
        let reader = app.tables["reader.comic"]
        XCTAssertTrue(reader.waitForExistence(timeout: 20))
        XCTAssertTrue(app.images["reader.comic.image.1"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.textViews["reader.text"].exists)
        attachScreenshot(app)
        reader.swipeUp()
        let retry = app.buttons["reader.comic.retry.2"]
        for _ in 0..<4 where !retry.isHittable { reader.swipeUp() }
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(retry.isHittable)
        retry.tap()
        XCTAssertTrue(app.images["reader.comic.image.2"].waitForExistence(timeout: 15))
        attachScreenshot(app)
        XCTAssertFalse(retry.exists)
        reader.swipeUp()
        XCTAssertTrue(app.images["reader.comic.image.3"].waitForExistence(timeout: 15))
        let third = app.images["reader.comic.image.3"]
        XCTAssertGreaterThan(third.frame.height, third.frame.width * 2)
        attachScreenshot(app)
        app.buttons["下一章"].tap()
        XCTAssertTrue(app.images["reader.comic.image.1"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["上一章"].isEnabled)
        app.buttons["上一章"].tap()
        XCTAssertTrue(app.images["reader.comic.image.1"].waitForExistence(timeout: 15))
        app.terminate()
    }

    func testResegmentationCanBeToggledInPagedAndContinuousReaders() throws {
        continueAfterFailure = false
        for mode in ["0", "3"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiDemo", "-uiDemoReader", "-pageAnim", mode, "-themeMode", "1"]
            app.launch()
            let reader = mode == "3" ? app.collectionViews["reader.continuous"] : app.textViews["reader.text"]
            XCTAssertTrue(reader.waitForExistence(timeout: 20))
            reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
            XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 5))
            app.buttons["设置"].tap()
            let toggle = app.switches["readerResegmentToggle"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            let original = toggle.value as? String
            print("[ResegmentToggle] \(toggle.debugDescription)")
            attachScreenshot(app)
            // SwiftUI exposes the complete Form row as a switch. Its center
            // can be empty row space; target the visible switch control.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            let changed = expectation(for: NSPredicate { _, _ in toggle.value as? String != original }, evaluatedWith: nil)
            wait(for: [changed], timeout: 5)
            XCTAssertNotEqual(toggle.value as? String, original)
            app.buttons["完成"].tap()
            XCTAssertTrue(reader.waitForExistence(timeout: 10))
            reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
            XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 5))
            app.buttons["设置"].tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            XCTAssertNotEqual(toggle.value as? String, original)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            let restored = expectation(for: NSPredicate { _, _ in toggle.value as? String == original }, evaluatedWith: nil)
            wait(for: [restored], timeout: 5)
            XCTAssertEqual(toggle.value as? String, original)
            app.buttons["完成"].tap()
            app.terminate()
        }
    }
    func testReopeningSourceSwitchUsesCachedVerificationAndCanRefresh() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoSourceSwitch", "-uiDemoSourceReference"]
        app.launch()
        let verification = app.staticTexts["sourceSwitch.verification.https://science.example"]
        XCTAssertTrue(verification.waitForExistence(timeout: 15))
        let ready = expectation(for: NSPredicate(format: "label CONTAINS %@", "可见片段相似"), evaluatedWith: verification)
        wait(for: [ready], timeout: 10)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://science.example|")).firstMatch.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)
        app.buttons["取消"].tap()
        app.buttons["选择书源"].tap()
        XCTAssertTrue(app.staticTexts["sourceSwitch.cache"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["sourceSwitch.reference"].label.contains("QQ 阅读（演示）"))
        XCTAssertTrue(verification.label.contains("100%"))
        XCTAssertFalse(app.buttons["sourceSwitch.confirm"].isEnabled)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://science.example|")).firstMatch.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)
        attachScreenshot(app)
        app.buttons["sourceSwitch.refresh"].tap()
        let cleared = expectation(for: NSPredicate { _, _ in !app.staticTexts["sourceSwitch.cache"].exists }, evaluatedWith: nil)
        wait(for: [cleared], timeout: 5)
        XCTAssertFalse(app.buttons["sourceSwitch.confirm"].isEnabled)
        let refreshed = expectation(for: NSPredicate(format: "label CONTAINS %@", "可见片段相似"), evaluatedWith: verification)
        wait(for: [refreshed], timeout: 10)
    }

    func testBackupExportAndCloudOptInCanBeCancelled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-themeMode", "1"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.exists && entry.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(entry.isHittable); entry.tap()
        XCTAssertTrue(app.navigationBars["备份与同步"].waitForExistence(timeout: 10))
        let toggle = app.switches["backup.cloudToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5)); XCTAssertEqual(toggle.value as? String, "0")
        for _ in 0..<6 { if toggle.isHittable { break }; app.swipeUp() }
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(app.buttons["启用并合并"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        for _ in 0..<6 { if app.buttons["backup.export"].isHittable { break }; app.swipeDown() }
        app.buttons["backup.export"].tap()
        let picker = app.otherElements["Browse View (Picker)"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        let dismissed = expectation(for: NSPredicate { _, _ in !picker.exists }, evaluatedWith: nil)
        wait(for: [dismissed], timeout: 5)
        XCTAssertTrue(app.buttons["backup.export"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backup.export"].isEnabled)
        attachScreenshot(app)
    }

    func testWebDAVConnectBackupAndRemoteRestorePreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-themeMode", "1"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.isHittable { break }; app.swipeUp() }
        entry.tap()
        let configure = app.buttons["backup.webdav.configure"]
        for _ in 0..<6 { if configure.isHittable { break }; app.swipeUp() }
        configure.tap()
        let address = app.textFields["backup.webdav.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5)); address.tap(); address.typeText("https://dav.example/dav/")
        let username = app.textFields["backup.webdav.username"]; username.tap(); username.typeText("fixture@example.com")
        let password = app.secureTextFields["backup.webdav.password"]; password.tap(); password.typeText("synthetic-password")
        app.buttons["backup.webdav.save"].tap()
        XCTAssertTrue(app.navigationBars["备份与同步"].waitForExistence(timeout: 5))
        let upload = app.buttons["backup.webdav.upload"]
        for _ in 0..<6 { if upload.isHittable { break }; app.swipeUp() }
        upload.tap()
        XCTAssertTrue(app.alerts["备份与同步"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["演示备份已保存，未上传到真实云端。"].exists)
        app.buttons["好"].tap()
        let list = app.buttons["backup.webdav.list"]
        for _ in 0..<6 { if list.isHittable { break }; app.swipeUp() }
        list.tap()
        let backup = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup.remote.item.")).firstMatch
        XCTAssertTrue(backup.waitForExistence(timeout: 10)); backup.tap()
        XCTAssertTrue(app.navigationBars["恢复预览"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["backup.restoreConfirm"].isEnabled)
        attachScreenshot(app)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.navigationBars["WebDAV 备份"].waitForExistence(timeout: 5))
        app.navigationBars["WebDAV 备份"].buttons.element(boundBy: 0).tap()
        let toggle = app.switches["backup.webdav.toggle"]
        let navigationBottom = app.navigationBars["备份与同步"].frame.maxY
        for _ in 0..<6 {
            if toggle.isHittable && toggle.frame.minY > navigationBottom && toggle.frame.maxY < app.frame.maxY - 100 { break }
            app.swipeDown()
        }
        XCTAssertGreaterThan(toggle.frame.minY, navigationBottom)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.alerts["启用 WebDAV 同步"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap(); app.buttons["启用并合并"].tap()
        XCTAssertEqual(toggle.value as? String, "1")
        let automatic = app.switches["backup.webDAV.automatic"]
        for _ in 0..<6 { if automatic.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(app.descendants(matching: .any)["backup.webDAV.lastAutomatic"].waitForExistence(timeout: 10))
        XCTAssertEqual(automatic.value as? String, "1")
        XCTAssertEqual(app.buttons["backup.webDAV.interval"].value as? String, "6 小时")
        automatic.switches.firstMatch.tap()
        XCTAssertEqual(automatic.value as? String, "0")
        attachScreenshot(app)
    }

    func testGoogleAutomaticBackupDefaultsOnAndRemembersOptOut() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-themeMode", "1"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.isHittable { break }; app.swipeUp() }
        entry.tap()
        let bind = app.buttons["backup.google.bind"]
        for _ in 0..<8 { if bind.isHittable { break }; app.swipeUp() }
        bind.tap()
        let toggle = app.switches["backup.googleDrive.automatic"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        for _ in 0..<6 { if toggle.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["backup.googleDrive.lastAutomatic"].waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        let interval = app.buttons["backup.googleDrive.interval"]
        for _ in 0..<6 { if interval.isHittable { break }; app.swipeUp() }
        XCTAssertEqual(interval.value as? String, "6 小时")
        interval.tap(); app.buttons["15 分钟"].tap()
        XCTAssertEqual(interval.value as? String, "15 分钟")
        interval.tap(); app.buttons["自定义…"].tap()
        let custom = app.textFields["backup.interval.customMinutes"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        custom.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        custom.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (custom.value as? String ?? "").count) + "0")
        XCTAssertEqual(custom.value as? String, "0")
        app.buttons["backup.interval.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["请输入 1～10080 分钟"].waitForExistence(timeout: 5), app.debugDescription)
        custom.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        custom.typeText(XCUIKeyboardKey.delete.rawValue + "37")
        XCTAssertEqual(custom.value as? String, "37")
        app.buttons["backup.interval.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(interval.value as? String, "37 分钟")
        attachScreenshot(app)
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        let list = app.buttons["backup.google.list"]
        for _ in 0..<6 { if list.isHittable { break }; app.swipeUp() }
        list.tap()
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup.remote.item."))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(items.count, 1)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertEqual(items.count, 1)
        let back = app.navigationBars["Google Drive 备份"].buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["备份与同步"].waitForExistence(timeout: 5))
        let disconnect = app.buttons["解除 Google 绑定"]
        for _ in 0..<6 { if disconnect.isHittable { break }; app.swipeUp() }
        disconnect.tap(); app.alerts["解除 Google 绑定？"].buttons["解除绑定"].tap()
        XCTAssertTrue(bind.waitForExistence(timeout: 5)); bind.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertEqual(interval.value as? String, "37 分钟")
        attachScreenshot(app)
    }

    func testGoogleBindingBackupAndConfirmedRemoteRestore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-themeMode", "2", "-uiDemoSlowBackup"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.isHittable { break }; app.swipeUp() }
        entry.tap()
        let bind = app.buttons["backup.google.bind"]
        for _ in 0..<8 { if bind.isHittable { break }; app.swipeUp() }
        bind.tap()
        let upload = app.buttons["backup.google.upload"]
        XCTAssertTrue(upload.waitForExistence(timeout: 5))
        for _ in 0..<6 { if upload.isHittable { break }; app.swipeUp() }
        upload.tap()
        let uploadProgress = app.descendants(matching: .any)["backup.rowProgress"]
        XCTAssertTrue(uploadProgress.waitForExistence(timeout: 2))
        XCTAssertGreaterThan(uploadProgress.frame.midX, upload.frame.midX)
        XCTAssertFalse(app.descendants(matching: .any)["backup.progress"].exists)
        attachScreenshot(app)
        XCTAssertTrue(app.alerts["备份与同步"].waitForExistence(timeout: 10)); app.buttons["好"].tap()
        app.buttons["backup.google.list"].tap()
        let backup = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup.remote.item.")).firstMatch
        XCTAssertTrue(backup.waitForExistence(timeout: 10))
        let rowY = backup.frame.minY
        let backupID = String(backup.identifier.dropFirst("backup.remote.item.".count))
        backup.tap()
        let previewProgress = app.descendants(matching: .any)["backup.remote.loading.\(backupID)"]
        XCTAssertTrue(previewProgress.waitForExistence(timeout: 2))
        XCTAssertGreaterThan(previewProgress.frame.midX, backup.frame.midX)
        XCTAssertEqual(backup.frame.minY, rowY, accuracy: 1)
        XCTAssertFalse(backup.isEnabled)
        XCTAssertFalse(app.staticTexts["正在读取…"].exists)
        attachScreenshot(app)
        XCTAssertTrue(app.navigationBars["恢复预览"].waitForExistence(timeout: 10))
        XCTAssertFalse(previewProgress.exists)
        app.buttons["backup.restoreConfirm"].tap()
        XCTAssertTrue(app.alerts["备份与同步"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["备份已合并恢复，原有数据已保留。"].exists)
        app.buttons["好"].tap()
        XCTAssertTrue(app.navigationBars["Google Drive 备份"].exists)
        attachScreenshot(app)
    }

    func testBackupRestorePreviewRequiresExplicitConfirmation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-uiBackupPreview", "-themeMode", "2"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.exists && entry.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(entry.isHittable); entry.tap()
        XCTAssertTrue(app.navigationBars["恢复预览"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["backup.preview.readRecords"].exists)
        XCTAssertTrue(app.staticTexts["2 条"].exists)
        XCTAssertTrue(app.staticTexts["128 分钟"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["backup.preview.searchHistory"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["backup.preview.rssHistory"].exists)
        XCTAssertTrue(app.buttons["backup.restoreConfirm"].isEnabled)
        XCTAssertTrue(app.staticTexts["3 个"].firstMatch.exists)
        attachScreenshot(app)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.navigationBars["备份与同步"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["backup.restoreConfirm"].exists)
    }

    func testConfirmedBackupRestoreReturnsToManagerAndReportsSuccess() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-uiBackupPreview", "-themeMode", "1"]
        app.launch()
        let entry = app.buttons["profile.icloud"]
        for _ in 0..<8 { if entry.exists && entry.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(entry.isHittable); entry.tap()
        XCTAssertTrue(app.navigationBars["恢复预览"].waitForExistence(timeout: 15))
        app.buttons["backup.restoreConfirm"].tap()
        XCTAssertTrue(app.alerts["备份与同步"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["备份已合并恢复，原有数据已保留。"].exists)
        app.buttons["好"].tap()
        XCTAssertTrue(app.navigationBars["备份与同步"].exists)
        XCTAssertTrue(app.buttons["backup.export"].isEnabled)
        attachScreenshot(app)
    }



    func testDownloadingKeepsDirectoryScrollableAndUpdatesCachedRows() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiCacheRegression", "-pageAnim", "4", "-themeMode", "1"]
        app.launch()
        XCTAssertTrue(app.textViews["reader.text"].waitForExistence(timeout: 20))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["目录"].tap()
        let current = app.buttons["reader.toc.chapter.demo://cache/369"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isHittable, "Opening the directory must locate the current chapter, not chapter one")
        XCTAssertEqual(current.value as? String, "已缓存")
        app.buttons["reader.toc.cacheMenu"].tap()
        app.buttons["缓存剩余章节"].tap()
        let result = app.staticTexts["reader.toc.cacheResult"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        let failed = expectation(for: NSPredicate { _, _ in !result.label.contains("失败 0 章") }, evaluatedWith: nil)
        wait(for: [failed], timeout: 8)
        let list = app.descendants(matching: .any)["reader.toc.list"].firstMatch
        XCTAssertTrue(list.exists)
        list.swipeUp(velocity: .fast)
        list.swipeUp(velocity: .fast)
        XCTAssertFalse(current.isHittable)
        list.swipeDown(velocity: .fast)
        app.buttons["reader.toc.current"].tap()
        XCTAssertTrue(current.isHittable)
        XCTAssertEqual(app.buttons["reader.toc.chapter.demo://cache/370"].value as? String, "已缓存")
        XCTAssertTrue(app.buttons["reader.toc.cacheStop"].isHittable)
        attachScreenshot(app)
        app.buttons["reader.toc.cacheStop"].tap()
        let stopped = expectation(for: NSPredicate { _, _ in !app.buttons["reader.toc.cacheStop"].exists }, evaluatedWith: nil)
        wait(for: [stopped], timeout: 5)
        app.navigationBars["目录"].buttons["关闭"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["目录"].tap()
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["reader.toc.chapter.demo://cache/370"].value as? String, "已缓存")
        attachScreenshot(app)
    }

    func testDefaultLayoutCanBeAppliedInPagedAndScrollReading() throws {
        continueAfterFailure = false
        for mode in ["4", "3"] {
            let app = launchAppearance(readingMode: mode, extraArguments: ["-readerTheme", "wechat", "-readerUseBackgroundImage", "NO"])
            let preset = app.buttons["reader.defaultLayout"]
            XCTAssertTrue(preset.waitForExistence(timeout: 5))
            preset.tap()
            app.buttons["完成"].tap()
            let dismissed = expectation(for: NSPredicate { _, _ in !app.navigationBars["阅读样式"].exists }, evaluatedWith: nil)
            wait(for: [dismissed], timeout: 5)
            let surface = mode == "3" ? app.collectionViews["reader.continuous"] : app.textViews["reader.text"]
            XCTAssertTrue(surface.waitForExistence(timeout: 10))
            let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            before.name = "默认排版 · 模式 \(mode)"
            before.lifetime = .keepAlways
            add(before)
            if mode == "4" {
                let viewport = app.otherElements["reader.viewport"]
                XCTAssertTrue(viewport.exists)
                // Clipping is checked in the native viewport test; this screen
                // capture also includes the intentionally raised footer.
                viewport.swipeLeft()
                let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2/")).firstMatch
                let progressed = progress.waitForExistence(timeout: 5)
                attachScreenshot(app)
                XCTAssertTrue(progressed)
                XCTAssertGreaterThan(surface.frame.minY, 50)
            } else {
                surface.swipeUp()
                attachScreenshot(app)
            }
            app.terminate()
        }
    }

    func testBackgroundSwitchRestoresPresetWithoutDeletingPhoto() throws {
        try exerciseBackgroundSwitch(readingMode: "0")
    }

    func testScrollBackgroundSwitchRestoresPresetWithoutDeletingPhoto() throws {
        try exerciseBackgroundSwitch(readingMode: "3")
    }

    private func exerciseBackgroundSwitch(readingMode: String) throws {
        continueAfterFailure = false
        let app = launchAppearance(readingMode: readingMode)
        let choose = app.buttons["选择背景图片"]
        scrollToAppearanceElement(choose, in: app)
        app.buttons["微信读书"].tap()
        choose.tap()
        let photo = app.images["PXGGridLayout-Info"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
        let dismissed = expectation(for: NSPredicate { _, _ in !cancel.exists }, evaluatedWith: nil)
        wait(for: [dismissed], timeout: 15)
        let useBackground = app.switches["使用背景图片"]
        scrollToAppearanceElement(useBackground, in: app)
        XCTAssertEqual(useBackground.value as? String, "1")
        app.buttons["完成"].tap()
        let imageColor = try backgroundRGB(in: app)

        func openAppearance() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            app.buttons["设置"].tap()
            XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5))
            app.buttons["reader.moreAppearance"].tap()
            XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 5))
            scrollToAppearanceElement(useBackground, in: app)
        }
        func closeAppearance() {
            app.navigationBars["阅读样式"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5))
            app.buttons["完成"].tap()
        }
        openAppearance()
        attachScreenshot(app)
        app.coordinate(withNormalizedOffset: CGVector(
            dx: 0.25, dy: useBackground.frame.midY / app.frame.height
        )).tap()
        XCTAssertEqual(useBackground.value as? String, "0")
        XCTAssertTrue(app.buttons["删除背景图片"].exists)
        closeAppearance()
        XCTAssertEqual(try backgroundRGB(in: app), [192, 237, 198])

        openAppearance()
        useBackground.tap()
        XCTAssertEqual(useBackground.value as? String, "1")
        closeAppearance()
        XCTAssertEqual(try backgroundRGB(in: app), imageColor)

        openAppearance()
        app.buttons["预设2"].tap()
        XCTAssertEqual(useBackground.value as? String, "0")
        closeAppearance()
        XCTAssertEqual(try backgroundRGB(in: app), [221, 192, 144])
    }

    private func backgroundRGB(in app: XCUIApplication) throws -> [Int] {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(
            x: image.width / 50, y: image.height * 28 / 100, width: 1, height: 1
        )))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes.prefix(3).map(Int.init)
    }

    func testBackgroundPickerCanBeOpenedRepeatedly() throws {
        continueAfterFailure = false
        let app = launchAppearance()
        for _ in 0..<3 {
            let choose = app.buttons["选择背景图片"]
            scrollToAppearanceElement(choose, in: app)
            choose.tap()
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            cancel.tap()
            XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 5))
        }
    }

    func testBackgroundPhotoCanBeSelectedAndReplaced() throws {
        try exerciseBackgroundPhotoSelection(usesLegacyUI: false)
    }

    func testLegacyBackgroundPhotoCanBeSelectedAndReplaced() throws {
        try exerciseBackgroundPhotoSelection(usesLegacyUI: true)
    }

    private func exerciseBackgroundPhotoSelection(usesLegacyUI: Bool) throws {
        continueAfterFailure = false
        let app = launchAppearance(usesLegacyUI: usesLegacyUI)
        for _ in 0..<2 {
            let choose = app.buttons["选择背景图片"]
            scrollToAppearanceElement(choose, in: app)
            choose.tap()
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            let photo = app.images["PXGGridLayout-Info"].firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 5), "Seed a demo image with simctl addmedia before running this test")
            photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let dismissed = expectation(for: NSPredicate { _, _ in !cancel.exists }, evaluatedWith: nil)
            wait(for: [dismissed], timeout: 15)
            XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 15))
            let useBackground = app.switches["使用背景图片"]
            scrollToAppearanceElement(useBackground, in: app)
            XCTAssertEqual(useBackground.value as? String, "1")
        }
    }

    func testFontPickerCanBePresentedAboveAppearanceAndReopened() throws {
        continueAfterFailure = false
        let app = launchAppearance()
        for _ in 0..<2 {
            let choose = app.buttons.matching(NSPredicate(format: "label IN %@", ["选择字体文件", "更换字体文件"])).firstMatch
            scrollToAppearanceElement(choose, in: app)
            XCTAssertTrue(app.staticTexts["段落缩进"].exists)
            choose.tap()
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            let pickerAppeared = cancel.waitForExistence(timeout: 10)
            if !pickerAppeared { print(app.debugDescription); attachScreenshot(app) }
            XCTAssertTrue(pickerAppeared)
            cancel.tap()
            XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 5))
        }
    }

    func testFontPickerInstallsSelectedTrueTypeFile() {
        continueAfterFailure = false
        let app = launchAppearance()
        let choose = app.buttons.matching(NSPredicate(format: "label IN %@", ["选择字体文件", "更换字体文件"])).firstMatch
        scrollToAppearanceElement(choose, in: app)
        if choose.label == "更换字体文件" {
            let reset = app.buttons["恢复默认字体"]
            scrollToAppearanceElement(reset, in: app)
            reset.tap()
        }
        XCTAssertEqual(choose.label, "选择字体文件")
        choose.tap()
        openImportFixtureFolder(in: app)
        let font = app.collectionViews["File View"].cells.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Reader-Test")
        ).firstMatch
        XCTAssertTrue(font.waitForExistence(timeout: 5))
        XCTAssertTrue(font.isEnabled)
        font.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开", "Import", "导入"])).firstMatch
        if open.waitForExistence(timeout: 3) {
            XCTAssertTrue(open.isEnabled)
            open.tap()
        }
        XCTAssertTrue(app.buttons["更换字体文件"].waitForExistence(timeout: 10), app.debugDescription)
        let installed = app.staticTexts["Reader-Test.ttf"]
        scrollToAppearanceElement(installed, in: app)
        XCTAssertTrue(installed.isHittable)

        // Selecting a non-font file must report a clear error without clearing the installed font.
        scrollToAppearanceElement(choose, in: app)
        choose.tap()
        openImportFixtureFolder(in: app)
        let nonFont = app.collectionViews["File View"].cells.matching(
            NSPredicate(format: "label BEGINSWITH %@", "TXT-Book")
        ).firstMatch
        XCTAssertTrue(nonFont.waitForExistence(timeout: 5))
        nonFont.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        if open.waitForExistence(timeout: 3) {
            XCTAssertTrue(open.isEnabled)
            open.tap()
        }
        let errorText = app.staticTexts["所选文件不是有效的字体文件，请选择 .ttf、.otf 或 .ttc 字体文件。"]
        XCTAssertTrue(errorText.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(installed.exists)

        let reset = app.buttons["恢复默认字体"]
        scrollToAppearanceElement(reset, in: app)
        reset.tap()
        XCTAssertEqual(choose.label, "选择字体文件")
    }

    func testBookmarkSelectionSurvivesLeavingAndReenteringReader() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-pageAnim", "0", "-themeMode", "1", "-textSize", "28", "-headerMode", "1"]
        app.launch()
        let book = app.staticTexts["山海入梦来"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 20))
        book.tap()
        XCTAssertTrue(app.textViews["reader.text"].waitForExistence(timeout: 20))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let bookmark = app.buttons["书签"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        XCTAssertEqual(bookmark.value as? String, "添加当前位置")
        bookmark.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        attachScreenshot(app)
        app.buttons["reader.headerBack"].tap()
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.tap()
        XCTAssertTrue(app.textViews["reader.text"].waitForExistence(timeout: 10))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        XCTAssertEqual(bookmark.value as? String, "已添加")
        app.buttons["更多"].tap()
        app.buttons["书签列表"].tap()
        XCTAssertTrue(app.navigationBars["书签"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["第一章 · 雨夜"].firstMatch.exists)
        app.buttons["关闭"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        bookmark.tap()
        waitForBookmarkValue("添加当前位置", on: bookmark)
        app.buttons["更多"].tap()
        app.buttons["书签列表"].tap()
        XCTAssertTrue(app.staticTexts["本书还没有书签"].waitForExistence(timeout: 5))
    }

    func testRemovingMultipleBookmarksOnOnePageCanBeCancelled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiDemoReaderMenu", "-defaultHomePage", "bookshelf",
                               "-pageAnim", "0", "-textSize", "12", "-lineSpacingExtra", "0", "-paragraphSpacing", "0"]
        app.launch()
        let bookmark = app.buttons["书签"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 10))
        XCTAssertEqual(bookmark.value as? String, "已添加")
        bookmark.tap()
        let remove = app.buttons["移除这些书签"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertEqual(bookmark.value as? String, "已添加")
        bookmark.tap()
        remove.tap()
        waitForBookmarkValue("添加当前位置", on: bookmark)
    }

    func testBookmarkOpensAtSamePageAndHeightAsBookshelf() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-defaultHomePage", "bookshelf", "-pageAnim", "0",
                               "-tipFooterRight", "4", "-textSize", "20"]
        app.launch()
        app.buttons["更多"].firstMatch.tap()
        app.buttons["本地书"].tap()
        openImportFixtureFolder(in: app)
        let file = app.collectionViews["File View"].cells.matching(NSPredicate(format: "label BEGINSWITH %@", "TXT-Paging")).firstMatch
        file.tap()
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开", "Import", "导入"])).firstMatch.tap()
        app.navigationBars["导入本地书"].buttons["导入"].tap()
        let book = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "TXT-Paging")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.tap()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        let secondPage = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "2/[0-9]+")).firstMatch
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5))
        let shelfTop = body.frame.minY
        let center = CGVector(dx: 0.5, dy: 0.5)
        body.coordinate(withNormalizedOffset: center).tap()
        let bookmark = app.buttons["书签"]
        bookmark.tap()
        app.buttons["返回"].tap()
        app.tabBars.buttons["我的"].tap()
        app.buttons["profile.bookmark"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "通向岸边的小路")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.tap()
        XCTAssertTrue(secondPage.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        XCTAssertEqual(body.frame.minY, shelfTop, accuracy: 1)
        body.coordinate(withNormalizedOffset: center).tap()
        XCTAssertEqual(bookmark.value as? String, "已添加")
        bookmark.tap()
        waitForBookmarkValue("添加当前位置", on: bookmark)
        app.buttons["返回"].tap()
        XCTAssertTrue(app.navigationBars["书签"].waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
    }

    private func waitForBookmarkValue(_ value: String, on button: XCUIElement) {
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: button)
        waitForExpectations(timeout: 5)
    }

    private func launchAppearance(readingMode: String = "0", usesLegacyUI: Bool = false, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiDemoReaderStyle", "-pageAnim", readingMode, "-themeMode", "1"]
        if usesLegacyUI { app.launchArguments.append("-uiLegacyCompatibility") }
        app.launch()
        XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 20))
        return app
    }

    private func scrollToAppearanceElement(_ element: XCUIElement, in app: XCUIApplication) {
        // Partly visible rows can be hittable while their center is inside
        // the home-indicator area, where a tap does not activate the button.
        let safeBottom = app.frame.maxY - 60
        for _ in 0..<12 {
            if element.exists && element.isHittable && element.frame.maxY <= safeBottom { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(element.exists && element.isHittable && element.frame.maxY <= safeBottom)
    }

    func testFailedChaptersAllowRetryMenuAndSourceSwitchInBothReadingModes() throws {
        try exerciseFailedChapters(partial: false)
    }

    func testPartialChaptersAllowRetryMenuAndSourceSwitchInBothReadingModes() throws {
        try exerciseFailedChapters(partial: true)
    }

    private func exerciseFailedChapters(partial: Bool) throws {
        continueAfterFailure = false
        for mode in ["3", "0"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiReaderFailure", "-pageAnim", mode, "-themeMode", "0"]
            if partial { app.launchArguments += ["-uiReaderPartialFailure"] }
            app.launch()
            let retry = app.buttons["reader.retryChapter"]
            XCTAssertTrue(retry.waitForExistence(timeout: 20))
            retry.tap()
            XCTAssertTrue(app.buttons["reader.failureChangeSource"].waitForExistence(timeout: 10))
            app.buttons["reader.failureChangeSource"].tap()
            XCTAssertTrue(app.navigationBars["为《长夜里的灯》换源"].waitForExistence(timeout: 10))
            app.buttons["取消"].tap()
            XCTAssertTrue(retry.waitForExistence(timeout: 10))
            if mode == "3" {
                app.collectionViews["reader.continuous"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
            } else {
                app.buttons["reader.failureMenu"].tap()
            }
            let changeSource = app.buttons["reader.changeSource"]
            XCTAssertTrue(changeSource.waitForExistence(timeout: 5))
            changeSource.tap()
            XCTAssertTrue(app.navigationBars["为《长夜里的灯》换源"].waitForExistence(timeout: 10))
            attachScreenshot(app)
            app.terminate()
        }
    }

    func testPagedReadingReportsPageCountAndTurnsWithinTheSameChapter() throws {
        try exercisePagedReading(mode: "4", fontSize: "28")
    }

    func testLargeFontPagedReadingKeepsWholeLinesWhenTurningPages() throws {
        try exercisePagedReading(mode: "0", fontSize: "40")
    }

    func testAnimatedPageDragsCanCancelAndTurnInBothDirections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for mode in ["0", "1", "2"] {
            app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiScrollRegression", "-pageAnim", mode,
                                   "-themeMode", "1", "-tipFooterRight", "4", "-textSize", "28"]
            app.launch()
            let body = app.textViews["reader.text"]
            XCTAssertTrue(body.waitForExistence(timeout: 10))
            let page = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+/[0-9]+")).firstMatch
            func waitForPage(_ number: Int) {
                let predicate = NSPredicate(format: "label BEGINSWITH %@", "\(number)/")
                expectation(for: predicate, evaluatedWith: page)
                waitForExpectations(timeout: 5)
            }
            waitForPage(1)
            let start = body.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.78))
            let short = body.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76))
            let across = body.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.65))
            start.press(forDuration: 0.12, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.3)
            waitForPage(1)
            start.press(forDuration: 0.12, thenDragTo: across, withVelocity: .slow, thenHoldForDuration: 0.6)
            waitForPage(2)
            body.swipeRight()
            waitForPage(1)
            app.terminate()
        }
    }

    func testCurlDragOpensAdjacentChaptersAtTheirFirstAndLastPages() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiScrollRegression", "-pageAnim", "2",
                               "-themeMode", "1", "-titleMode", "0", "-tipFooterRight", "4", "-textSize", "28"]
        app.launch()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 15))
        let footer = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+/[0-9]+")).firstMatch
        func waitForPage(_ number: Int) {
            expectation(for: NSPredicate(format: "label BEGINSWITH %@", "\(number)/"), evaluatedWith: footer)
            waitForExpectations(timeout: 5)
        }
        waitForPage(1)
        let initialChapter = try XCTUnwrap(body.value as? String)
        let last = try XCTUnwrap(footer.label.split(separator: "/").last.flatMap { Int($0) })
        XCTAssertGreaterThan(last, 1)
        for number in 2...last {
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            waitForPage(number)
        }
        body.swipeLeft()
        waitForPage(1)
        XCTAssertNotEqual(body.value as? String, initialChapter)
        body.swipeRight()
        waitForPage(last)
        XCTAssertEqual(body.value as? String, initialChapter)
    }

    func testCoverTapAcrossChapterBoundaryShowsHeadingOnFirstPage() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoTab", "settings", "-uiDemoFiles",
                               "-pageAnim", "0", "-themeMode", "1", "-titleMode", "0", "-tipFooterRight", "4", "-textSize", "20"]
        app.launch()
        app.navigationBars["文件管理"].buttons["更多"].tap()
        app.buttons["导入 TXT / EPUB"].firstMatch.tap()
        let browse = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
        if browse.exists && !browse.isSelected { browse.tap() }
        openImportFixtureFolder(in: app)
        let file = app.collectionViews["File View"].cells.matching(NSPredicate(format: "label BEGINSWITH %@", "TXT-Paging")).firstMatch
        file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开", "Import", "导入"])).firstMatch
        if open.exists { open.tap() }
        let book = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "TXT-Paging", "书架："
        )).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.tap()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 20))
        let footer = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+/[0-9]+")).firstMatch
        XCTAssertTrue(footer.waitForExistence(timeout: 5))
        let total = try XCTUnwrap(footer.label.split(separator: "/").last.flatMap { Int($0) })
        XCTAssertGreaterThan(total, 1)
        let next = body.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        func waitForPage(_ number: Int) {
            expectation(for: NSPredicate(format: "label BEGINSWITH %@", "\(number)/"), evaluatedWith: footer)
            waitForExpectations(timeout: 5)
        }
        func checkChapterHeading() throws {
            waitForPage(1)
            let screenshot = try XCTUnwrap(body.screenshot().image.cgImage)
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hans"]
            request.regionOfInterest = CGRect(x: 0, y: 0.75, width: 1, height: 0.25)
            try VNImageRequestHandler(cgImage: screenshot).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            XCTAssertTrue(lines.joined().filter { !$0.isWhitespace }.contains("第二章灯塔"), lines.description)
        }
        for number in 2...total {
            next.tap()
            waitForPage(number)
        }
        next.tap()
        try checkChapterHeading()
        body.swipeRight()
        waitForPage(total)
        next.tap()
        try checkChapterHeading()
        next.tap()
        waitForPage(2)
        body.swipeRight()
        try checkChapterHeading()
    }

    private func exercisePagedReading(mode: String, fontSize: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiScrollRegression", "-uiPagingDiagnostics", "-pageAnim", mode, "-themeMode", "1", "-tipFooterRight", "6", "-textSize", fontSize]
        app.launch()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 20))
        let page = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+/[0-9]+.*")).firstMatch
        let ready = expectation(for: NSPredicate { _, _ in
            print("[PagedReader] \(body.label) footer=\(page.label)")
            let total = page.label.split(separator: "/").last?.split(separator: " ").first.flatMap { Int($0) } ?? 0
            return page.exists && page.label.hasPrefix("1/") && total > 1
        }, evaluatedWith: nil)
        wait(for: [ready], timeout: 10)
        let chapter = body.value as? String
        let viewport = app.otherElements["reader.viewport"]
        // Old persisted left/right page actions must now open the menu without turning.
        for x in [0.8, 0.2] {
            let side = viewport.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
            side.tap()
            XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 5))
            XCTAssertTrue(page.label.hasPrefix("1/"))
            viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let closed = expectation(for: NSPredicate { _, _ in !app.buttons["目录"].exists }, evaluatedWith: nil)
            wait(for: [closed], timeout: 5)
        }
        let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        let next = expectation(for: NSPredicate { _, _ in page.label.hasPrefix("2/") }, evaluatedWith: nil)
        wait(for: [next], timeout: 5)
        print("[PagedReader second] \(body.label) frame=\(body.frame)")
        XCTAssertEqual(body.frame.minY, viewport.frame.minY, accuracy: 0.5)
        XCTAssertEqual(body.frame.height, viewport.frame.height, accuracy: 0.5)
        XCTAssertEqual(body.value as? String, chapter)
        attachScreenshot(app)
        viewport.swipeRight()
        let previous = expectation(for: NSPredicate { _, _ in page.label.hasPrefix("1/") }, evaluatedWith: nil)
        wait(for: [previous], timeout: 5)
        XCTAssertEqual(body.value as? String, chapter)
        attachScreenshot(app)
    }

    func testDirectoryKeepsCurrentPageAndSliderJumpsToLastChapter() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiScrollRegression", "-pageAnim", "0",
                               "-themeMode", "1", "-tipFooterRight", "6", "-textSize", "24"]
        app.launch()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 20))
        let pageTwo = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2/")).firstMatch
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        XCTAssertTrue(pageTwo.waitForExistence(timeout: 5))
        func showMenu() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        showMenu()
        app.buttons["目录"].tap()
        let currentRow = app.buttons["reader.toc.20"]
        XCTAssertTrue(currentRow.waitForExistence(timeout: 5))
        XCTAssertTrue(currentRow.isHittable)
        XCTAssertFalse(currentRow.label.contains("本章"))
        XCTAssertLessThan(app.navigationBars["目录"].frame.minY, app.frame.height * 0.12)
        attachScreenshot(app)
        app.buttons["倒序"].tap()
        XCTAssertTrue(currentRow.isHittable)
        currentRow.tap()
        XCTAssertTrue(pageTwo.exists)

        showMenu()
        let slider = app.sliders["reader.chapterSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 1)
        let moved = expectation(for: NSPredicate { _, _ in
            (body.value as? String ?? "").contains("第80章")
        }, evaluatedWith: nil)
        wait(for: [moved], timeout: 10)
        XCTAssertTrue(slider.isHittable)
        XCTAssertFalse(app.buttons["reader.returnToPosition"].exists)
        attachScreenshot(app)
    }

    func testDraggingChapterSliderLoadsTheReleasedChapterInBothReadingModes() {
        continueAfterFailure = false
        for mode in ["0", "3"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiDemoReaderMenu", "-pageAnim", mode, "-themeMode", "1"]
            app.launch()
            let slider = app.sliders["reader.chapterSlider"]
            XCTAssertTrue(slider.waitForExistence(timeout: 15))
            let reader = mode == "3" ? app.collectionViews["reader.continuous"] : app.textViews["reader.text"]
            func drag(from start: CGFloat, to end: CGFloat, chapter: Int, title: String) {
                let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5))
                let target = slider.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.5))
                thumb.press(forDuration: 0.1, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0)
                let expected = mode == "3" ? "chapter=\(chapter - 1) " : title
                let loaded = expectation(for: NSPredicate(format: "value CONTAINS %@", expected), evaluatedWith: reader)
                wait(for: [loaded], timeout: 10)
            }
            drag(from: 0.05, to: 0.5, chapter: 3, title: "第三章 · 潮声")
            drag(from: 0.5, to: 0.05, chapter: 1, title: "第一章 · 雨夜")
            drag(from: 0.75, to: 0.98, chapter: 5, title: "第五章 · 天明")
            app.terminate()
        }
    }

    func testPagedReadingChapterNavigationDirectorySearchAndSettings() throws {
        try exerciseChapterNavigationAndSettings(usesLegacyUI: false)
    }

    func testLegacyReadingChapterNavigationDirectorySearchAndPhotoPicker() throws {
        try exerciseChapterNavigationAndSettings(usesLegacyUI: true)
    }

    private func exerciseChapterNavigationAndSettings(usesLegacyUI: Bool) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-pageAnim", "0", "-themeMode", "1"]
        if usesLegacyUI { app.launchArguments.append("-uiLegacyCompatibility") }
        app.launch()
        let body = app.textViews["reader.text"]
        XCTAssertTrue(body.waitForExistence(timeout: 20))
        func waitForChapter(_ title: String) {
            let ready = expectation(for: NSPredicate { _, _ in
                (body.value as? String ?? "").contains(title)
            }, evaluatedWith: nil)
            wait(for: [ready], timeout: 15)
        }
        func showMenu() {
            if !app.buttons["目录"].exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 5))
        }
        waitForChapter("第一章 · 雨夜")
        showMenu()
        XCTAssertFalse(app.buttons["上一章"].isEnabled)
        app.buttons["下一章"].tap()
        waitForChapter("第二章 · 灯塔")
        showMenu()
        app.buttons["上一章"].tap()
        waitForChapter("第一章 · 雨夜")

        showMenu()
        app.buttons["目录"].tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForExistence(timeout: 5))
        let chapterSearch = app.searchFields["搜索章节"]
        chapterSearch.tap()
        chapterSearch.typeText("天明")
        app.staticTexts["第五章 · 天明"].tap()
        waitForChapter("第五章 · 天明")
        showMenu()
        XCTAssertFalse(app.buttons["下一章"].isEnabled)

        app.buttons["更多"].tap()
        app.buttons["搜索正文"].tap()
        XCTAssertTrue(app.navigationBars["正文搜索"].waitForExistence(timeout: 5))
        let contentSearch = app.searchFields["搜索本章"]
        contentSearch.tap()
        contentSearch.typeText("灯塔")
        let match = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "林深推开阁楼的窗")).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5))
        match.tap()
        XCTAssertFalse(app.navigationBars["正文搜索"].exists)

        showMenu()
        app.buttons["书签"].tap()
        app.buttons["更多"].tap()
        app.buttons["书签列表"].tap()
        XCTAssertTrue(app.navigationBars["书签"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["第五章 · 天明"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()

        showMenu()
        app.buttons["目录"].tap()
        XCTAssertTrue(app.staticTexts["reader.toc.cachedSummary"].waitForExistence(timeout: 5))
        app.buttons["reader.toc.cacheMenu"].tap()
        app.buttons["缓存管理"].tap()
        XCTAssertTrue(app.navigationBars["缓存管理"].waitForExistence(timeout: 5))
        app.navigationBars["缓存管理"].buttons["关闭"].tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForExistence(timeout: 5))
        app.navigationBars["目录"].buttons["关闭"].tap()

        showMenu()
        XCTAssertFalse(app.buttons["外观"].exists)
        let dayNight = app.buttons["reader.toggleDayNight"]
        let initialMode = dayNight.label
        dayNight.tap()
        XCTAssertTrue(app.buttons["设置"].isHittable, "切换日夜间后菜单应保持打开")
        XCTAssertNotEqual(dayNight.label, initialMode)
        dayNight.tap()
        XCTAssertEqual(dayNight.label, initialMode)

        app.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["阅读亮度"].isHittable)
        let systemBrightness = app.switches["reader.followSystemBrightness"]
        XCTAssertTrue(systemBrightness.isHittable)
        if systemBrightness.value as? String == "0" { systemBrightness.tap() }
        app.sliders["阅读亮度"].adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertEqual(systemBrightness.value as? String, "0")
        systemBrightness.tap()
        XCTAssertEqual(systemBrightness.value as? String, "1")
        XCTAssertTrue(app.navigationBars["阅读设置"].exists)
        XCTAssertFalse(app.navigationBars["阅读样式"].exists)
        app.buttons["reader.quickDefaultLayout"].tap()
        let size = app.staticTexts["reader.quickFontSize"]
        XCTAssertEqual(size.value as? String, "20")
        app.buttons["增大字号"].tap()
        XCTAssertEqual(size.value as? String, "21")
        app.buttons["减小字号"].tap()
        XCTAssertEqual(size.value as? String, "20")
        attachScreenshot(app)

        for attempt in 0..<2 {
            app.buttons["reader.moreAppearance"].tap()
            XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 5))
            if usesLegacyUI && attempt == 0 {
                let choose = app.buttons["选择背景图片"]
                scrollToAppearanceElement(choose, in: app)
                choose.tap()
                let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 10))
                cancel.tap()
                XCTAssertTrue(app.navigationBars["阅读样式"].waitForExistence(timeout: 5))
            }
            app.navigationBars["阅读样式"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["reader.moreAppearance"].isHittable)
            XCTAssertEqual(size.value as? String, "20")
        }
        app.buttons["完成"].tap()
        waitForChapter("第五章 · 天明")
        attachScreenshot(app)
    }

    func testContinuousDirectoryJumpsToSelectedChapter() throws {
        let (app, reader) = launchReader(shortChapters: false)
        let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.72))
        let end = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.40))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        func showMenu() { reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        showMenu()
        let origin = try value("position", in: reader)
        XCTAssertGreaterThan(origin, 0)
        app.buttons["目录"].tap()
        let search = app.searchFields["搜索章节"]
        search.tap()
        search.typeText("70")
        let target = app.buttons["reader.toc.69"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()
        let moved = expectation(for: NSPredicate { _, _ in
            (reader.value as? String ?? "").contains("chapter=69 ")
        }, evaluatedWith: nil)
        wait(for: [moved], timeout: 10)
        let back = app.buttons["reader.returnToPosition"]
        if !back.isHittable { showMenu() }
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        let returned = expectation(for: NSPredicate { _, _ in
            (try? self.value("position", in: reader)) == origin
        }, evaluatedWith: nil)
        wait(for: [returned], timeout: 10)
        XCTAssertFalse(back.exists)
    }

    func testForwardAndReverseFlicksKeepMomentumAcrossChapterInsertion() throws {
        let (app, reader) = launchReader(shortChapters: false, delayedLoads: true)
        let initial = try value("chapter", in: reader)
        for _ in 0..<6 { flick(reader, forward: true) }
        let forward = try value("chapter", in: reader)
        XCTAssertGreaterThan(forward, initial + 2)
        for _ in 0..<6 { flick(reader, forward: false) }
        XCTAssertLessThan(try value("chapter", in: reader), forward)
        XCTAssertGreaterThan(try value("decelInsertions", in: reader), 0)
        XCTAssertGreaterThan(try value("continued", in: reader), 0)
        XCTAssertEqual(try value("interrupted", in: reader), 0)
        attachScreenshot(app)
    }

    func testManyShortChaptersFlowPastTheInitialWindow() throws {
        let (app, reader) = launchReader(shortChapters: true)
        let initial = try value("chapter", in: reader)
        for _ in 0..<4 { flick(reader, forward: true) }
        let forward = try value("chapter", in: reader)
        XCTAssertGreaterThan(forward, initial + 5)
        for _ in 0..<4 { flick(reader, forward: false) }
        XCTAssertLessThan(try value("chapter", in: reader), forward)
        XCTAssertEqual(try value("interrupted", in: reader), 0)
        attachScreenshot(app)
    }

    private func launchReader(shortChapters: Bool, delayedLoads: Bool = false) -> (XCUIApplication, XCUIElement) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoReader", "-uiScrollRegression", "-pageAnim", "3", "-themeMode", "0"]
        if shortChapters { app.launchArguments.append("-uiShortChapters") }
        if delayedLoads { app.launchArguments.append("-uiDelayedScrollLoads") }
        app.launch()
        let reader = app.collectionViews["reader.continuous"]
        XCTAssertTrue(reader.waitForExistence(timeout: 20))
        var lastInitialState = "<not reported>"
        let ready = expectation(for: NSPredicate { _, _ in
            let text = reader.value as? String ?? "<missing>"
            if text != lastInitialState {
                print("[ContinuousReaderInitial] \(text)")
                lastInitialState = text
            }
            return text.contains("chapter=20 ") && !text.contains("chapters=1 ")
        }, evaluatedWith: nil)
        wait(for: [ready], timeout: 20)
        return (app, reader)
    }

    private func flick(_ reader: XCUIElement, forward: Bool) {
        let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: forward ? 0.8 : 0.2))
        let end = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: forward ? 0.2 : 0.8))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func value(_ name: String, in reader: XCUIElement) throws -> Int {
        let fields = (reader.value as? String ?? "").split(separator: " ")
        let field = try XCTUnwrap(fields.first { $0.hasPrefix(name + "=") })
        let value = try XCTUnwrap(Int(field.dropFirst(name.count + 1)))
        print("[ContinuousReader] \(reader.value ?? "")")
        return value
    }

    func testSourceListAutomaticallyShowsScopedReferenceComparison() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoSourceSwitch", "-uiDemoSourceReference"]
        app.launch()
        let result = app.staticTexts["sourceSwitch.verification.https://science.example"]
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        let verified = expectation(for: NSPredicate(format: "label CONTAINS %@", "可见片段相似"), evaluatedWith: result)
        wait(for: [verified], timeout: 10)
        XCTAssertTrue(app.staticTexts["sourceSwitch.reference"].label.contains("QQ 阅读（演示）"))
        XCTAssertTrue(result.label.contains("正文多于参照"))
        XCTAssertFalse(app.buttons["sourceSwitch.confirm"].isEnabled)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Automatic-visible-reference-comparison"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSourceListGroupsEqualBodiesWithoutAnOfficialReference() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoSourceSwitch", "-uiDemoSourceGroups"]
        app.launch()
        let group = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "同文组 1", "2 个书源")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 15))
        XCTAssertTrue(group.label.contains("未验证"))
        XCTAssertTrue(app.staticTexts["sourceSwitch.reference.unavailable"].label.contains("不代表正确"))
        XCTAssertFalse(app.buttons["sourceSwitch.confirm"].isEnabled)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Unverified-identical-body-group"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSourceSearchFiltersCandidatesAndKeepsTheSelectedPreview() {
        continueAfterFailure = false
        let app = launchSourceSwitchPreview()
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://science.example|")).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://audio.example|")).firstMatch
        let search = app.textFields["sourceSwitch.search"]
        XCTAssertTrue(search.exists)
        search.tap()
        search.typeText("SCIENCE\n")
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(second.exists)
        first.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)

        search.tap()
        app.buttons["sourceSwitch.search.clear"].tap()
        search.typeText("no-such-source\n")
        XCTAssertTrue(app.staticTexts["没有匹配的书源"].waitForExistence(timeout: 5))
        XCTAssertFalse(first.exists)
        XCTAssertFalse(second.exists)
        waitForSourcePreview("远方书库的本章正文", in: app)
        XCTAssertTrue(app.buttons["sourceSwitch.confirm"].isEnabled)
        app.buttons["sourceSwitch.search.clear"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.exists)
        attachScreenshot(app)
        app.buttons["sourceSwitch.confirm"].tap()
        let current = app.staticTexts["sourceSwitch.demo.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.label, "当前书源：远方书库")
    }

    func testSourceSwitchPreviewsCurrentChapterUntilExplicitConfirmation() {
        continueAfterFailure = false
        let app = launchSourceSwitchPreview()
        let confirm = app.buttons["sourceSwitch.confirm"]
        XCTAssertFalse(confirm.isEnabled)
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://science.example|")).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://audio.example|")).firstMatch
        first.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)
        XCTAssertTrue(app.navigationBars["为《长夜里的灯》换源"].exists)
        XCTAssertEqual(app.staticTexts["sourceSwitch.preview.mapping"].label, "仅目录标题匹配")
        XCTAssertEqual(app.staticTexts["sourceSwitch.preview.chapter"].label, "第二章 · 灯塔")
        XCTAssertTrue(confirm.isEnabled)
        attachScreenshot(app)

        second.tap()
        waitForSourcePreview("听见故事的本章正文", in: app)
        XCTAssertTrue(app.navigationBars["为《长夜里的灯》换源"].exists)
        XCTAssertEqual(app.staticTexts["sourceSwitch.preview.mapping"].label, "按进度定位")
        first.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)
        confirm.tap()
        let dismissed = expectation(for: NSPredicate { _, _ in
            !app.navigationBars["为《长夜里的灯》换源"].exists
        }, evaluatedWith: nil)
        wait(for: [dismissed], timeout: 5)
        XCTAssertEqual(app.staticTexts["sourceSwitch.demo.current"].label, "当前书源：远方书库")
    }

    func testCancelSourcePreviewKeepsTheOriginalSource() {
        continueAfterFailure = false
        let app = launchSourceSwitchPreview()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sourceSwitch.candidate.https://science.example|")).firstMatch.tap()
        waitForSourcePreview("远方书库的本章正文", in: app)
        app.buttons["取消"].tap()
        let current = app.staticTexts["sourceSwitch.demo.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.label, "当前书源：经典文学馆")
        XCTAssertFalse(app.navigationBars["为《长夜里的灯》换源"].exists)
    }

    private func launchSourceSwitchPreview() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiDemo", "-uiDemoSourceSwitch", "-themeMode", "1"]
        app.launch()
        XCTAssertTrue(app.navigationBars["为《长夜里的灯》换源"].waitForExistence(timeout: 20))
        return app
    }

    private func waitForSourcePreview(_ text: String, in app: XCUIApplication) {
        let content = app.staticTexts["sourceSwitch.preview.content"]
        let loaded = expectation(for: NSPredicate { _, _ in content.exists && content.label.contains(text) }, evaluatedWith: nil)
        wait(for: [loaded], timeout: 10)
    }

    private func attachScreenshot(_ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
