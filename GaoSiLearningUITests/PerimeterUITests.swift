import CoreGraphics
import Foundation
import XCTest

final class PerimeterUITests: XCTestCase {
    private let origin = "http://127.0.0.1:48194"
    private let hidden = "本题暂无已审核的分步图解。"
    private let stem = "花坛长八米，宽三米。围一圈需要多少米？"

    func testPublishedLessonRetestFeedbackAndWithdrawal() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-gs_backend_host", origin]
        app.launch()
        let phone = app.textFields["请输入培训系统手机号"]
        XCTAssertTrue(phone.waitForExistence(timeout: 20))
        phone.tap()
        phone.typeText("00031900103")
        let password = app.secureTextFields["请输入密码"]
        password.tap()
        password.typeText("fixture-only")
        app.buttons["立即登录"].tap()

        openLesson(in: app)
        XCTAssertTrue(app.staticTexts[hidden].waitForExistence(timeout: 10))
        try stage("delayed")
        app.buttons["重新加载"].tap()
        XCTAssertTrue(app.staticTexts["复测将于 2099-01-01 开放。"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[stem].exists)
        XCTAssertFalse(app.buttons["提交首次复测"].exists)

        try stage("ready")
        back(in: app)
        openLesson(in: app)
        XCTAssertTrue(app.staticTexts["第 1 / 1 步"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["这道错题有一轮复测待完成，提交后可以回看分步讲解。"].exists)
        XCTAssertFalse(app.staticTexts["从一个角出发。"].exists)
        XCTAssertFalse(app.staticTexts["围一圈回到起点。"].exists)
        XCTAssertFalse(app.buttons["下一步"].isEnabled)
        XCTAssertTrue(app.staticTexts[stem].exists)
        let answer = app.textViews["我的答案"]
        reveal(answer, in: app)
        answer.tap()
        answer.typeText("22")
        let reason = app.textViews["我的理由"]
        reveal(reason, in: app)
        reason.tap()
        reason.typeText("Two long and two short sides")
        let submit = app.buttons["提交首次复测"]
        reveal(submit, in: app)
        submit.tap()
        XCTAssertTrue(app.staticTexts["已提交，等待老师复核。"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["提交首次复测"].exists)

        try stage("reviewed")
        back(in: app)
        openLesson(in: app)
        let feedback = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "老师复核：能独立解释")).firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 10))
        XCTAssertTrue(feedback.label.contains("四条边均已计入。"))
        XCTAssertTrue(app.staticTexts["第 1 / 2 步"].exists)
        app.buttons["下一步"].tap()
        XCTAssertTrue(app.staticTexts["围一圈回到起点。"].exists)
        try stage("withdrawn")
        back(in: app)
        openLesson(in: app)
        XCTAssertTrue(app.staticTexts[hidden].waitForExistence(timeout: 10))
        let evidence = try fixtureRequest("/__fixture", method: "GET")
        XCTAssertEqual(evidence["submissions"] as? Int, 1)
        XCTAssertEqual(evidence["pausedOpens"] as? Int, 1)
        XCTAssertEqual(evidence["views"] as? Int, 2)
    }

    private func openLesson(in app: XCUIApplication) {
        let question = app.staticTexts["给彩纸围一圈彩带"]
        XCTAssertTrue(question.waitForExistence(timeout: 15))
        question.tap()
        let button = app.alerts.buttons["教师发布的分步图解"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    private func back(in app: XCUIApplication) {
        app.navigationBars["错题分步图解"].buttons.firstMatch.tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews.firstMatch
        let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for _ in 0..<6 where !element.isHittable {
            lower.press(forDuration: 0.05, thenDragTo: upper)
        }
        XCTAssertTrue(element.isHittable)
    }

    private func stage(_ value: String) throws {
        XCTAssertEqual(try fixtureRequest("/__fixture/" + value, method: "POST")["stage"] as? String, value)
    }

    private func fixtureRequest(_ path: String, method: String) throws -> [String: Any] {
        var request = URLRequest(url: try XCTUnwrap(URL(string: origin + path)))
        request.httpMethod = method
        request.timeoutInterval = 5
        let complete = expectation(description: path)
        var result: Data?
        URLSession.shared.dataTask(with: request) { data, response, error in
            XCTAssertNil(error)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            result = data
            complete.fulfill()
        }.resume()
        wait(for: [complete], timeout: 6)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(result)) as? [String: Any])
    }
}
