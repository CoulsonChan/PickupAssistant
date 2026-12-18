import XCTest
import UIKit

final class Flows: XCTestCase {
    @MainActor func testDay() { verify("-light") }
    @MainActor func testNight() { verify("-dark") }

    @MainActor func testMealCodeIsIgnoredInDemo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["station-东门驿站"].waitForExistence(timeout: 12))
        app.buttons["导入"].firstMatch.tap()
        app.buttons["识别并导入"].firstMatch.tap()
        app.buttons["继续导入"].firstMatch.tap()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let message = "外卖柜取件码 998811，请凭码取餐"
        field.typeText(message)
        XCTAssertEqual(field.value as? String, message)
        app.buttons["识别并导入"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["未识别到快递信息，请核对取件码后重试。"].waitForExistence(timeout: 5))
    }

    @MainActor func testPickupCharacterInDemo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["station-东门驿站"].waitForExistence(timeout: 12))
        app.buttons["导入"].firstMatch.tap()
        // Import the demo seed to reach an empty editor, without using the clipboard.
        app.buttons["识别并导入"].firstMatch.tap()
        app.buttons["继续导入"].firstMatch.tap()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let message = "快递已到北门驿站，开柜码 609812"
        field.typeText(message)
        XCTAssertEqual(field.value as? String, message)
        let submit = app.buttons["识别并导入"].firstMatch
        submit.tap()
        XCTAssertTrue(app.staticTexts["未识别到快递信息，请核对取件码后重试。"].waitForExistence(timeout: 5))
        // Tapping below the last line places the insertion point at the end.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).tap()
        field.typeText("，请领取")
        XCTAssertEqual(field.value as? String, message + "，请领取")
        submit.tap()
        XCTAssertTrue(app.buttons["查看北门驿站"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["609812"].exists)
    }

    @MainActor private func verify(_ mode: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", mode, "-pickup.shortcut.auto.lastCheck", "0", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = mode + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func tap(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.exists || button.waitForExistence(timeout: 5), label)
            button.tap()
        }
        let east = app.buttons["station-东门驿站"]
        let west = app.buttons["station-西门快递柜"]
        XCTAssertTrue(east.waitForExistence(timeout: 8))
        capture("Home")
        let pickup = app.buttons["已取件"].firstMatch
        east.swipeLeft()
        XCTAssertFalse(pickup.exists)
        XCTAssertTrue(east.exists)
        XCTAssertTrue(west.isHittable)
        west.swipeLeft()
        XCTAssertTrue(pickup.waitForExistence(timeout: 4))
        XCTAssertTrue(west.exists)
        capture("HomeSwipe")
        pickup.tap()
        XCTAssertTrue(east.exists)
        XCTAssertFalse(west.exists)
        tap("撤销")
        XCTAssertTrue(west.waitForExistence(timeout: 4))
        tap("station-东门驿站")
        XCTAssertTrue(app.buttons["全部标记为已取件"].waitForExistence(timeout: 5))
        capture("Station")
        tap("全部标记为已取件")
        XCTAssertTrue(app.buttons["确认已取"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["确认已取走全部 3 件包裹？"].waitForExistence(timeout: 5))
        capture("Confirm")
        if mode == "-light" {
            tap("取消")
            XCTAssertTrue(app.staticTexts["待取 3 件"].waitForExistence(timeout: 4))
            tap("全部标记为已取件")
            XCTAssertTrue(app.staticTexts["确认已取走全部 3 件包裹？"].waitForExistence(timeout: 5))
        }
        tap("确认已取")
        XCTAssertTrue(west.exists || west.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["station-东门驿站"].exists)
        app.buttons["撤销"].firstMatch.tap()
        XCTAssertTrue(app.buttons["station-东门驿站"].waitForExistence(timeout: 5))
        tap("导入")
        XCTAssertTrue(app.buttons["识别并导入"].waitForExistence(timeout: 4))
        capture("Input")
        tap("automatic-import")
        XCTAssertTrue(app.buttons["open-shortcuts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["add-shortcut"].exists)
        capture("Shortcuts")
        if app.buttons["keyword-menu"].exists {
            XCTAssertTrue(app.buttons["check-shortcut"].exists)
            XCTAssertTrue(app.buttons["export-shortcut"].exists)
            tap("keyword-menu")
            tap("丰巢")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "粘贴「丰巢」"))
                .firstMatch.waitForExistence(timeout: 4))
            tap("keyword-menu")
            tap("取")
        } else {
            let multi = app.buttons["查看预设关键词"]
            if multi.exists {
                multi.tap()
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "提货"))
                    .firstMatch.waitForExistence(timeout: 4))
                multi.tap()
            } else {
                XCTAssertTrue(app.staticTexts["信息包含「取」"].exists)
            }
            XCTAssertFalse(app.buttons["check-shortcut"].exists)
        }
        if #available(iOS 27, *), app.buttons["trigger-example"].exists {
            tap("trigger-example")
            tap("完成")
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["识别并导入"].waitForExistence(timeout: 4))
        tap("识别并导入")
        XCTAssertTrue(app.buttons["查看东门驿站"].waitForExistence(timeout: 4))
        capture("Result")
        tap("查看东门驿站")
        XCTAssertTrue(app.staticTexts["待取 4 件"].waitForExistence(timeout: 4))
        tap("parcel-3-207")
        XCTAssertTrue(app.buttons["一键复制"].waitForExistence(timeout: 5))
        capture("Parcel")
        tap("短信原文")
        XCTAssertTrue(app.staticTexts["【中通快递】您的快递已到东门驿站，请凭 3-207 取件。"].waitForExistence(timeout: 4))
        tap("标记为已取件")
        XCTAssertTrue(app.staticTexts["待取 3 件"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("导入")
        if app.buttons["继续导入"].waitForExistence(timeout: 2) { tap("继续导入") }
        XCTAssertTrue(app.staticTexts["粘贴即导入"].waitForExistence(timeout: 5))
        capture("Paste")
        #if targetEnvironment(simulator)
            UIPasteboard.general.setItems(
                [["public.utf8-plain-text": "【顺丰速运】您的快递已到北门驿站，取件码 8-123。"]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
            let paste = app.buttons["paste-import"].firstMatch
            if paste.waitForExistence(timeout: 3) {
                paste.tap()
            } else {
                app.buttons.matching(NSPredicate(format: "label IN %@", ["粘贴", "Paste"])).firstMatch.tap()
            }
            XCTAssertTrue(app.buttons["查看北门驿站"].waitForExistence(timeout: 5))
        #endif
    }
}
