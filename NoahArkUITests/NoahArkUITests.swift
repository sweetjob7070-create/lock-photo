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
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5),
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
        XCTAssertTrue(app.tabBars.firstMatch.exists)
    }
}
