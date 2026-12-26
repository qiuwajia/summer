import XCTest

/// 纯 UI 端到端测试：Runner 内不发起任何 HTTP/WebSocket 请求，也不启动并发 Task，
/// 避免 XCTest Runner 因网络资源未释放导致 testmanagerd 完成回调悬挂。
/// 对端 Bob 的真实 WebSocket 连接、发申请、回消息与收消息校验由 Mac 端
/// `server/test/ui-test-harness.mjs`（`scripts/test-ios-cloud-ui.sh` 启动）完成。
final class CloudChatUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testRealtimeFriendRequestDMChatAndGroupCreation() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-cloudServerURL", "http://127.0.0.1:18987",
            "-cloudAutoLoginEmail", "alice_ui@test.com",
            "-cloudAutoLoginPassword", "Passw0rdA",
        ]
        app.launch()

        // 进入消息 Tab
        app.tabBars.buttons.element(boundBy: 3).tap()

        // 1. 自动登录成功，WebSocket 实时连接建立（Bob-Bot 检测到 Alice 上线后自动发好友申请）
        let hubTabs = app.segmentedControls.firstMatch
        XCTAssertTrue(hubTabs.waitForExistence(timeout: 25), "自动登录后未进入云端消息主页")
        let connectedLabel = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '实时已连接'")).firstMatch
        XCTAssertTrue(connectedLabel.waitForExistence(timeout: 15), "WebSocket 实时通道未连接成功")

        // 2. B 发出的好友申请 -> A 不刷新页面，只靠 WS 推送出现「申请(1)」角标
        let reqTabButton = app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "申请(")).firstMatch
        XCTAssertTrue(reqTabButton.waitForExistence(timeout: 15), "A 未通过 WebSocket 实时收到好友申请角标")
        let shot1 = XCTAttachment(screenshot: app.screenshot())
        shot1.name = "01_friend_request_realtime_badge"
        shot1.lifetime = .keepAlways
        add(shot1)

        reqTabButton.tap()
        let acceptBtn = app.buttons["accept-request-btn-BobUI"]
        XCTAssertTrue(acceptBtn.waitForExistence(timeout: 6), "申请列表未显示 BobUI 的申请")
        acceptBtn.tap()

        // 3. 同意后自动进入私聊，A 用真实键盘输入并发送，Bob-Bot 在其真实 WS 上验证收到
        let input = app.textFields["cloud-chat-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 12), "同意好友申请后未自动进入私聊界面")
        input.tap()
        input.typeText("Hello Bob, from Alice UI")
        app.buttons["cloud-chat-send"].tap()

        // 4. Bob-Bot 收到后通过后端回复 -> A 的屏幕不手动刷新直接出现对方消息气泡
        let peerBubble = app.staticTexts["Hi Alice, WS push works!"]
        XCTAssertTrue(peerBubble.waitForExistence(timeout: 15), "A 未实时显示 B 通过 WS 推送的新消息")
        let shot2 = XCTAttachment(screenshot: app.screenshot())
        shot2.name = "02_dm_both_sides_realtime_messages"
        shot2.lifetime = .keepAlways
        add(shot2)

        // 5. 返回消息主页，通过 UI 创建群聊（含好友 BobUI）
        let backBtn = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(backBtn.waitForExistence(timeout: 6))
        backBtn.tap()

        let plusBtn = app.buttons["cloud-hub-plus-btn"]
        XCTAssertTrue(plusBtn.waitForExistence(timeout: 8), "未返回消息主页")
        plusBtn.tap()
        let newGroupMenu = app.buttons["新建群聊"].firstMatch
        if !newGroupMenu.waitForExistence(timeout: 3) {
            app.staticTexts["新建群聊"].firstMatch.tap()
        } else {
            newGroupMenu.tap()
        }

        let groupNameField = app.textFields["group-name-field"]
        XCTAssertTrue(groupNameField.waitForExistence(timeout: 6), "未打开建群弹窗")
        groupNameField.tap()
        groupNameField.typeText("Morning Walkers\n")

        let friendRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "BobUI")).firstMatch
        XCTAssertTrue(friendRow.waitForExistence(timeout: 6), "建群列表里找不到好友 BobUI")
        friendRow.tap()

        let createBtn = app.buttons["group-create-btn"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 3) && createBtn.isEnabled, "选择成员后建群按钮不可用")
        createBtn.tap()

        let groupInfoBtn = app.buttons["group-info-btn"]
        if !groupInfoBtn.waitForExistence(timeout: 10) {
            let anyMatch = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "group-info-btn")).firstMatch
            XCTAssertTrue(anyMatch.waitForExistence(timeout: 4), "建群成功后未自动进入群聊页")
        }

        // 6. 群内发消息，Bob-Bot 在群会话的 WS 事件中校验收到且发送者为 AliceUI
        let input2 = app.textFields["cloud-chat-input"]
        XCTAssertTrue(input2.waitForExistence(timeout: 6))
        input2.tap()
        input2.typeText("Group hello from Alice")
        app.buttons["cloud-chat-send"].tap()
        XCTAssertTrue(app.staticTexts["Group hello from Alice"].waitForExistence(timeout: 8), "群消息未上屏")

        let shot3 = XCTAttachment(screenshot: app.screenshot())
        shot3.name = "03_group_chat_realtime_message"
        shot3.lifetime = .keepAlways
        add(shot3)

        // 主动关闭被测 App，确保其 WebSocket 与 URLSession 在测试会话收尾前释放
        app.terminate()
    }
}
