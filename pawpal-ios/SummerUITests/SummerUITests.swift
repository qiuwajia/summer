import XCTest

final class SummerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testCustomDogAndFootprintsFlow() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. 我的 -> 添加/管理狗狗 -> 添加一只新狗狗档案
        let profileTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 10))
        profileTab.tap()

        let addBtn = app.buttons["+ 添加 / 管理"]
        XCTAssertTrue(addBtn.waitForExistence(timeout: 6), "添加狗狗按钮应存在")
        addBtn.tap()

        let nameField = app.textFields["adddog-name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 6), "添加档案弹窗应打开")
        nameField.tap()
        nameField.typeText("Max")
        let breedField = app.textFields["adddog-breed"]
        breedField.tap()
        breedField.typeText("Corgi")
        app.buttons["adddog-save"].tap()

        XCTAssertTrue(app.staticTexts["Max"].waitForExistence(timeout: 6), "保存后新狗狗 Max 应立即显示在「我的」档案中")
        attach(app, name: "01_profile_custom_dog")

        // 2. 「我发起的活动」真实列表弹窗可打开并关闭
        let hostedBtn = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "我发起的活动")).firstMatch
        if hostedBtn.waitForExistence(timeout: 3) {
            hostedBtn.tap()
            let closeHosted = app.buttons["mywalks-close"]
            XCTAssertTrue(closeHosted.waitForExistence(timeout: 5))
            closeHosted.tap()
            XCTAssertTrue(closeHosted.waitForNonExistence(timeout: 5))
        }

        // 3. 「我和狗狗 · 足迹」载入示例并手动补点
        let fpMenu = app.buttons["profile-menu-footprints"]
        XCTAssertTrue(fpMenu.waitForExistence(timeout: 6), "我和狗狗·足迹入口存在")
        fpMenu.tap()
        XCTAssertTrue(app.staticTexts["把每一次撒欢，钉在地图上"].waitForExistence(timeout: 8))

        let sampleBtn = app.buttons["footprints-load-samples"]
        if sampleBtn.waitForExistence(timeout: 2) {
            sampleBtn.tap()
            sleep(3)
        }
        attach(app, name: "02_footprints_map_and_samples")

        let manualBtn = app.buttons["footprints-manual-open"]
        XCTAssertTrue(manualBtn.waitForExistence(timeout: 6))
        manualBtn.tap()
        XCTAssertTrue(app.textFields["manual-name-field"].waitForExistence(timeout: 6))
        app.buttons["保存"].firstMatch.tap()
        sleep(2)
        attach(app, name: "03_footprints_after_manual_add")
    }

    func testSearchSheetAndQuestNavigation() throws {
        let app = XCUIApplication()
        app.launch()

        let searchBtn = app.buttons["discover-search-btn"]
        XCTAssertTrue(searchBtn.waitForExistence(timeout: 10))
        searchBtn.tap()
        let input = app.textFields["search-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 6))
        input.tap()
        input.typeText("coffee")
        sleep(1)
        attach(app, name: "04_search_sheet")

        let doneBtn = app.buttons["完成"].firstMatch
        if doneBtn.waitForExistence(timeout: 2) {
            doneBtn.tap()
            sleep(1)
        }
        let questTitle = app.staticTexts["任务中心"].firstMatch
        if questTitle.waitForExistence(timeout: 4) {
            let goBtn = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "逛逛附近")).firstMatch
            XCTAssertTrue(goBtn.waitForExistence(timeout: 4))
            goBtn.tap()
            sleep(2)
            XCTAssertFalse(app.staticTexts["任务中心"].exists, "点击未完成任务后应关闭任务弹窗并跳转到对应页面")
            attach(app, name: "05_after_quest_goto")
        }
    }
}
