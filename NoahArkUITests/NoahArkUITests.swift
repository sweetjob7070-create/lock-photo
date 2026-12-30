import XCTest

/// 全頁面使用檢查:自動點遍每個功能頁並截圖。
/// 目的不是斷言每個像素,而是抓「按鈕沒反應 / 閃退 / 導航錯頁」,
/// 截圖留給人看版面壓迫、文字削切、玻璃分層、按鈕顏色。
/// 在 Codemagic 的 noahark-uitest workflow 以模擬器執行,
/// 截圖與 .xcresult 會上傳為 artifacts。
final class NoahArkUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        // 系統權限彈窗(健康/行事曆/提醒/照片/通知):一律先拒絕,
        // 頁面本身仍要能開、不能閃退;授權後的狀態另外人工驗。
        addUIInterruptionMonitor(withDescription: "permission") { alert in
            for label in ["不允許", "Don't Allow", "取消", "Cancel"] {
                let button = alert.buttons[label]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }
        app.launch()
    }

    private func screenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 新手引導變暗提示卡:出現就按「知道了」。
    private func dismissHintIfNeeded() {
        let ok = app.buttons["知道了"].firstMatch
        if ok.waitForExistence(timeout: 1.5) {
            ok.tap()
        }
    }

    private func tapTab(_ title: String) {
        let tab = app.tabBars.buttons[title].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "快捷列找不到 \(title)")
        tab.tap()
        dismissHintIfNeeded()
    }

    /// 從首頁捲動找到功能卡並點進去(卡片是 NavigationLink,
    /// 以標題文字定位,避開快捷列同名格)。
    private func openFromHome(_ title: String) -> Bool {
        tapTab("主頁")
        for _ in 0..<6 {
            let card = app.buttons
                .matching(NSPredicate(format: "label CONTAINS %@", title))
                .allElementsBoundByIndex
                .first { $0.frame.minY < app.frame.height - 110 && $0.isHittable }
            if let card {
                card.tap()
                dismissHintIfNeeded()
                return true
            }
            app.swipeUp()
        }
        return false
    }

    private func goBack() {
        let back = app.navigationBars.buttons.firstMatch
        if back.exists && back.isHittable {
            back.tap()
        } else {
            app.swipeRight()
        }
        dismissHintIfNeeded()
    }

    func testHomeAndEditHome() {
        // 第一次啟動挑選頁
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始"))
            .firstMatch
        if start.waitForExistence(timeout: 3) {
            screenshot("00-first-launch")
            start.tap()
        }
        XCTAssertTrue(app.tabBars.buttons["主頁"].firstMatch.waitForExistence(timeout: 5),
                      "首頁快捷列沒出現")
        screenshot("01-home")

        // 編輯首頁按鈕必須有反應(2026-12-30 使用者回報沒反應)
        var edit = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "編輯首頁"))
            .firstMatch
        for _ in 0..<5 where !edit.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(edit.isHittable, "編輯首頁按鈕點不到")
        edit.tap()
        let done = app.buttons["完成"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3),
                      "點編輯首頁後沒進編輯狀態(完成鈕沒出現)")
        screenshot("02-home-editing")
        done.tap()
    }

    func testEveryFeaturePage() {
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始"))
            .firstMatch
        if start.waitForExistence(timeout: 3) { start.tap() }

        let features = ["習慣養成", "姨媽來了", "時光手帳", "今日片段",
                        "天天記帳", "購物清單", "庫存盤點", "載具條碼",
                        "整理相簿", "倒數紀念", "訂閱管理"]
        for (index, title) in features.enumerated() {
            let opened = openFromHome(title)
            XCTAssertTrue(opened, "首頁找不到或點不進 \(title)")
            guard opened else { continue }
            // 進頁後 App 還活著、不是閃退回桌面
            XCTAssertEqual(app.state, .runningForeground,
                           "\(title) 進頁後 App 不在前景(疑似閃退)")
            screenshot(String(format: "10-%02d-%@", index, title))
            app.swipeUp()
            screenshot(String(format: "11-%02d-%@-scrolled", index, title))
            app.swipeDown()
            goBack()
        }

        tapTab("設定")
        screenshot("12-settings")
        app.swipeUp()
        screenshot("13-settings-scrolled")
    }

    func testExpenseSalaryAndBudget() {
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始"))
            .firstMatch
        if start.waitForExistence(timeout: 3) { start.tap() }

        XCTAssertTrue(openFromHome("天天記帳"), "進不了天天記帳")

        // 薪水計算:點了要進薪水頁,不能閃退回主頁、不能跳預算管理
        let salary = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "薪水計算"))
            .firstMatch
        XCTAssertTrue(salary.waitForExistence(timeout: 5), "找不到薪水計算鈕")
        salary.tap()
        dismissHintIfNeeded()
        XCTAssertEqual(app.state, .runningForeground, "點薪水計算後閃退")
        screenshot("20-salary")
        goBack()
        XCTAssertTrue(salary.waitForExistence(timeout: 5),
                      "薪水計算滑回後沒回天天記帳")

        let budget = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "預算管理"))
            .firstMatch
        XCTAssertTrue(budget.waitForExistence(timeout: 5), "找不到預算管理鈕")
        budget.tap()
        dismissHintIfNeeded()
        XCTAssertEqual(app.state, .runningForeground, "點預算管理後閃退")
        screenshot("21-budget")
        goBack()
    }

    func testPageSwipeSwitchesTab() {
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始"))
            .firstMatch
        if start.waitForExistence(timeout: 3) { start.tap() }
        tapTab("主頁")
        // 頁面左右滑切快捷頁(2026-12-30 使用者回報沒反應)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: to)
        screenshot("30-after-page-swipe")
        // 切頁後仍在前景且快捷列還在
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.tabBars.buttons["主頁"].firstMatch.exists)
    }

    // MARK: - 逐頁逐按鈕爬行(2026-12-30 使用者要求)
    // 每個功能頁:截圖(上/捲下)、收集所有可點按鈕、逐一點、
    // 點後截圖並記錄導航標題,回不去就從首頁重進。
    // 破壞性/外部按鈕跳過並記錄,不真的刪資料、不登出、不外連。
    private var crawlLog: [String] = []

    private let skipWords = ["刪除", "登出", "移除", "清除", "重置", "還原備份",
                             "匯入", "購買", "付款", "撥打", "LINE", "Google",
                             "Apple 登入", "綁定", "解除", "註銷", "封鎖",
                             "上島", "登入", "註冊", "驗證碼", "傳送", "寄出", "分享", "匯出"]

    private func navTitle() -> String {
        let bar = app.navigationBars.firstMatch
        return bar.exists ? bar.identifier : ""
    }

    private func visibleButtons() -> [(label: String, frame: CGRect)] {
        var seen = Set<String>()
        var out: [(String, CGRect)] = []
        for b in app.buttons.allElementsBoundByIndex {
            let label = b.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, b.isHittable else { continue }
            guard b.frame.minY > 40, b.frame.maxY < app.frame.height - 95 else { continue }
            guard b.frame.width > 10, b.frame.height > 10 else { continue }
            if seen.contains(label) { continue }
            seen.insert(label)
            out.append((label, b.frame))
        }
        return out
    }

    private func dismissSheetOrAlert() {
        for label in ["取消", "Cancel", "關閉", "知道了", "好", "完成", "略過"] {
            let b = app.buttons[label].firstMatch
            if b.exists && b.isHittable && b.frame.maxY < app.frame.height - 95 {
                b.tap()
                Thread.sleep(forTimeInterval: 0.6)
                return
            }
        }
        // sheet 下滑關閉
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        from.press(forDuration: 0.05, thenDragTo: to)
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func crawlPage(_ title: String, index: Int) {
        screenshot(String(format: "40-%02d-%@-top", index, title))
        // 收集按鈕:上半 + 捲下後下半
        var labels = visibleButtons().map { $0.label }
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.5)
        screenshot(String(format: "41-%02d-%@-bottom", index, title))
        for l in visibleButtons().map({ $0.label }) where !labels.contains(l) {
            labels.append(l)
        }
        app.swipeDown()
        Thread.sleep(forTimeInterval: 0.5)
        crawlLog.append("## \(title):共 \(labels.count) 個按鈕 \(labels)")

        var tapped = 0
        for label in labels {
            if tapped >= 22 { crawlLog.append("- \(title):超過22個,其餘未點 \(label)"); continue }
            if skipWords.contains(where: { label.contains($0) }) {
                crawlLog.append("- \(title) 跳過(破壞性/外部):\(label)")
                continue
            }
            // 找按鈕(可能要捲)
            var target: XCUIElement?
            for attempt in 0..<4 {
                let cand = app.buttons.matching(NSPredicate(format: "label == %@", label))
                    .allElementsBoundByIndex
                    .first { $0.isHittable && $0.frame.maxY < app.frame.height - 95 && $0.frame.minY > 40 }
                if let cand { target = cand; break }
                if attempt < 2 { app.swipeUp() } else { app.swipeDown() }
                Thread.sleep(forTimeInterval: 0.4)
            }
            guard let btn = target else {
                crawlLog.append("- \(title) 找不到/點不到:\(label)")
                continue
            }
            tapped += 1
            btn.tap()
            Thread.sleep(forTimeInterval: 1.0)
            dismissHintIfNeeded()
            let state = app.state == .runningForeground ? "前景" : "不在前景(疑似閃退/外連)"
            screenshot(String(format: "42-%02d-%@-tap%02d-%@", index, title, tapped,
                              String(label.prefix(12)).replacingOccurrences(of: "/", with: "-")))
            crawlLog.append("- \(title) 點「\(label)」-> nav=\(navTitle()) \(state)")
            XCTAssertEqual(app.state, .runningForeground, "\(title) 點 \(label) 後不在前景")
            if app.state != .runningForeground { app.activate(); Thread.sleep(forTimeInterval: 1) }
            // 返回:先 sheet/alert,再導航返回,最後重進功能頁
            dismissSheetOrAlert()
            goBack()
            Thread.sleep(forTimeInterval: 0.5)
            let backOnPage = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title))
                .firstMatch.exists || navTitle().contains(title)
                || visibleButtons().contains { labels.contains($0.label) }
            if !backOnPage {
                crawlLog.append("  (回不到 \(title),從首頁重進)")
                if !openFromHome(title) {
                    crawlLog.append("  !! 重進 \(title) 失敗,停止此頁")
                    return
                }
            }
        }
    }

    func testCrawlEveryButton() throws {
        if ProcessInfo.processInfo.environment["UITEST_DARK"] == "1" {
            throw XCTSkip("深色模式只跑截圖")
        }
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始")).firstMatch
        if start.waitForExistence(timeout: 3) { start.tap() }
        screenshot("39-home-before-crawl")
        let features = ["習慣養成", "姨媽來了", "時光手帳", "今日片段",
                        "天天記帳", "購物清單", "庫存盤點", "載具條碼",
                        "整理相簿", "倒數紀念", "訂閱管理"]
        for (index, title) in features.enumerated() {
            if openFromHome(title) {
                crawlPage(title, index: index)
                goBack()
            } else {
                crawlLog.append("## \(title):首頁點不進去 !!")
                screenshot(String(format: "43-%02d-%@-cannot-open", index, title))
            }
        }
        tapTab("設定")
        crawlPage("設定", index: 20)
        let log = XCTAttachment(string: crawlLog.joined(separator: "\n"))
        log.name = "crawl-log"
        log.lifetime = .keepAlways
        add(log)
    }

    func testDarkScreenshots() throws {
        guard ProcessInfo.processInfo.environment["UITEST_DARK"] == "1" else {
            throw XCTSkip("只在深色模式跑")
        }
        let start = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "就這樣開始")).firstMatch
        if start.waitForExistence(timeout: 3) { start.tap() }
        screenshot("50-dark-home")
        let features = ["習慣養成", "姨媽來了", "時光手帳", "今日片段",
                        "天天記帳", "購物清單", "庫存盤點", "載具條碼",
                        "整理相簿", "倒數紀念", "訂閱管理"]
        for (index, title) in features.enumerated() {
            if openFromHome(title) {
                screenshot(String(format: "51-%02d-dark-%@", index, title))
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.5)
                screenshot(String(format: "52-%02d-dark-%@-bottom", index, title))
                goBack()
            }
        }
        tapTab("設定")
        screenshot("53-dark-settings")
    }
}
