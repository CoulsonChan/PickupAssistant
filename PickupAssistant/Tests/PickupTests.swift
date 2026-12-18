import XCTest

@testable import PickupAssistant

final class PickupTests: XCTestCase {
    func testSignedResourceAndConnectionCheck() throws {
        if let file = PickupShortcut.file {
            XCTAssertEqual(file.lastPathComponent, PickupShortcut.name + ".shortcut")
            XCTAssertEqual(try Data(contentsOf: file).prefix(4), Data("AEA1".utf8))
        }
        if #available(iOS 27, *) {
            XCTAssertTrue(PickupShortcut.hasRule)
            XCTAssertEqual(PickupShortcut.name, "取件助手短信自动化")
            XCTAssertNil(PickupShortcut.checkURL())
            XCTAssertEqual(PickupShortcut.setupURL?.host, "open-shortcut")
            XCTAssertTrue(PickupShortcut.shareURL != nil || PickupShortcut.automationFile != nil)
            XCTAssertEqual(PickupShortcut.keywords, ["取"])
            XCTAssertNotEqual(PickupShortcut.shareURL?.absoluteString, "https://www.icloud.com/shortcuts/135f427088824557bf00626f2a4f51af")
            let path = try XCTUnwrap(Bundle.main.url(forResource: "Published", withExtension: "plist", subdirectory: "Shortcut27"))
            let raw = try Data(contentsOf: path)
            let template = try XCTUnwrap(PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any])
            let triggers = try XCTUnwrap(template["WFWorkflowTriggers"] as? [[String:Any]])
            let words = try triggers.map { trigger -> String in
                XCTAssertEqual(trigger["WFTriggerIdentifier"] as? String, "WFMessageTrigger")
                let p = try XCTUnwrap(trigger["WFTriggerSerializedParameters"] as? [String: Any])
                let c = try XCTUnwrap(p["WFMessageConditions"] as? [String: Any])
                let v = try XCTUnwrap(c["Value"] as? [String: Any])
                let filters = try XCTUnwrap(v["WFActionParameterFilterTemplates"] as? [[String: Any]])
                XCTAssertEqual(filters.count, 1)
                let item = try XCTUnwrap(filters.first)
                XCTAssertEqual(item["Property"] as? String, "Message")
                XCTAssertEqual(item["Operator"] as? Int, 1)
                return try XCTUnwrap((item["Values"] as? [String: String])?["Text"])
            }
            XCTAssertEqual(words.sorted(), PickupShortcut.keywords.sorted())
            XCTAssertEqual(Set(words).count, words.count)
            return
        }
        XCTAssertNotNil(PickupShortcut.file)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = try XCTUnwrap(PickupShortcut.checkURL(defaults: defaults))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(url.scheme, "shortcuts")
        XCTAssertEqual(url.host, "run-shortcut")
        XCTAssertEqual(items.first { $0.name == "name" }?.value, "取件助手自动导入")
        let token = try XCTUnwrap(items.first { $0.name == "text" }?.value)
        XCTAssertNil(PickupShortcut.handleCheck("取件码 8-123", defaults: defaults))
        XCTAssertNil(defaults.object(forKey: PickupShortcut.lastCheck))
        XCTAssertTrue(PickupShortcut.handleCheck(token, defaults: defaults)?.contains("连接成功") == true)
        XCTAssertGreaterThan(defaults.double(forKey: PickupShortcut.lastCheck), 0)
        XCTAssertTrue(PickupShortcut.handleCheck(token, defaults: defaults)?.contains("过期") == true)
    }

    @MainActor func testPickupImportsAndDeduplication() throws {
        let db = try Library(inMemory: true)
        let cases = [
            "请凭 3-201 取件", "取货码 3-202", "快递已到，凭 3-203 领取",
            "东门驿站，凭 3-204 领取", "丰巢，凭 3-205 领取", "菜鸟，凭 3-206 领取",
            "请取件，开柜码 3-207", "自提码 3-208，请领取", "包裹已到，凭 3-209 领取", "提货码 3-210，请取货",
        ]
        let time = Date()
        for message in cases {
            XCTAssertEqual(try db.receive(message, at: time, forwarded: true).added.count, 1, message)
        }
        let overlapping = "【菜鸟】快递包裹已到东门驿站，取件码 5-999。"
        for i in 0..<5 {
            let result = try db.receive(overlapping, at: time, forwarded: true)
            XCTAssertEqual(result.added.count, i == 0 ? 1 : 0)
        }
        for message in ["快递查询验证码 123456", "自提优惠券 123456", "你的包裹正在派送", "菜鸟登录码 123456"] {
            XCTAssertTrue(try db.receive(message, at: time, forwarded: true).ids.isEmpty)
        }
        XCTAssertEqual(db.pending.count, 11)
        XCTAssertEqual(db.preferences.total, 11)
    }

    @MainActor func testEachMessageRequiresPickupCharacter() throws {
        let db = try Library(inMemory: true)
        let rejected = [
            "快递已到东门驿站", "开柜码 3-207", "自提码 3-208", "提货码 3-210",
            "【京东快递】您的包裹已送达北门自提点，提货码 458923",
            "【韵达】快递已存入一号智能柜，开柜码为 009231",
            "【丰巢】快递已到，开柜码 3-301、3-302",
        ]
        let now = Date()
        let failed = try db.receive(rejected.joined(separator: "\n\n"), at: now, forwarded: true)
        XCTAssertEqual(failed.failed, rejected)
        XCTAssertTrue(db.parcels.isEmpty)
        XCTAssertNil(db.preferences.lastForward)
        XCTAssertNil(db.preferences.lastUnrecognizedForward)

        let mixed = [rejected[1], "请凭 3-207 领取", rejected[2]].joined(separator: "\r\n\r\n")
        let report = try db.receive(mixed, at: now)
        XCTAssertEqual(report.failed, [rejected[1], rejected[2]])
        XCTAssertEqual(db.pending.map(\.code), ["3-207"])
        XCTAssertEqual(db.preferences.total, 1)
    }

    @MainActor func testBroadTriggerFiltersUnrelatedMessagesSilently() throws {
        let db = try Library(inMemory: true)
        let now = Date()
        let valid = "【中通快递】已到影城驿站，凭 005183 领取。"
        try db.receive(valid, at: now, forwarded: true)
        let last = try XCTUnwrap(db.preferences.lastForward)
        let unrelated = [
            "请凭 123456 取餐", "外卖柜取件码 987654", "请凭 123456 领取礼品", "凭 776655 领取",
            "电影取票，请凭 321654 领取", "网盘提取码 123456", "快递取件验证码 123456",
            "快递取件码 123456，回复退订", "取件码 123456，点击领取红包", "取款密码 123456",
            "菜鸟登录动态码 678901，请勿领取", "请凭 123456 取药", "快递取件码 123456，转账确认",
        ]
        for text in unrelated {
            XCTAssertTrue(try db.receive(text, at: now, forwarded: true).ids.isEmpty, text)
            XCTAssertEqual(db.preferences.lastForward, last)
            XCTAssertNil(db.preferences.lastUnrecognizedForward, text)
        }
        XCTAssertEqual(db.pending.map(\.code), ["005183"])
        let manual = try db.receive((unrelated + [valid]).joined(separator: "\n\n"), at: now)
        XCTAssertEqual(manual.failed, unrelated)
        XCTAssertEqual(manual.repeated.count, 1)
        XCTAssertEqual(db.preferences.total, 1)
    }

    @MainActor func testForwardFeedback() throws {
        let db = try Library(inMemory: true)
        let text = "【顺丰速运】您的快递已到北门驿站，取件码 8-123、8-124。"
        let date = Date()
        XCTAssertEqual(db.forwardStatus, "去设置")
        try db.receive("取件码", at: date, forwarded: true)
        XCTAssertNotNil(db.preferences.lastUnrecognizedForward)
        XCTAssertNil(db.preferences.lastForward)
        XCTAssertTrue(db.parcels.isEmpty)
        XCTAssertEqual(try db.receive(text, at: date).added.count, 2)
        XCTAssertNil(db.preferences.lastForward)
        XCTAssertEqual(try db.receive(text, at: date, forwarded: true).repeated.count, 2)
        XCTAssertNotNil(db.preferences.lastForward)
        XCTAssertNil(db.preferences.lastUnrecognizedForward)
        XCTAssertEqual(db.pending.count, 2)
        try db.receive("取件码", at: date, forwarded: true)
        XCTAssertNotNil(db.preferences.lastForward)
        XCTAssertNotNil(db.preferences.lastUnrecognizedForward)
        try db.remove([], clear: true)
        XCTAssertEqual(db.forwardStatus, "去设置")
    }

    func testNotificationFormats() {
        let fixtures = [
            ("【菜鸟】包裹已到南门菜鸟驿站，请凭 3-206 取件。", "南门菜鸟驿站", "3-206"),
            ("【丰巢】快递已存入西门快递柜，取件码：682419。", "西门快递柜", "682419"),
            ("【京东快递】您的包裹已送达北门自提点，提货码 458923，请及时领取。", "北门自提点", "458923"),
            ("【顺丰速运】快递已放在北门驿站，取件码 8-123。", "北门驿站", "8-123"),
            ("【中通快递】您的快递已到东门驿站，请凭 3-207 取件。", "东门驿站", "3-207"),
            ("【圆通速递】请到小区快递超市凭7-125取件。", "小区快递超市", "7-125"),
            ("【韵达】快递已存入一号智能柜，开柜码为 009231，请及时取件。", "一号智能柜", "009231"),
            ("【邮政】包裹到达学校代收点，取件码：２－３４５。", "学校代收点", "2-345"),
            ("【邮政】包裹取件码 660299。", "", "660299"),
            ("【中通】请凭 002156 领取。", "", "002156"),
            ("请到东门驿站，3-310 取快递。", "东门驿站", "3-310"),
        ]
        for (text, station, code) in fixtures {
            let parsed = MessageParser.parse(text)
            XCTAssertEqual(parsed.parcels.map(\.code), [code], text)
            XCTAssertEqual(parsed.parcels.first?.station, station, text)
            XCTAssertEqual(parsed.parcels.first?.original, text)
        }
    }
    func testFiltering() {
        for text in [
            "验证码 123456", "【菜鸟】快递登录验证码 151282", "优惠券 取件码 123456", "快递运单号 123456789", "会议室密码 123456",
            "快递预计 2026-12-20 到达", "取件码 123456，验证码 654321", "取件码 123456，回复退订",
        ] {
            XCTAssertTrue(MessageParser.parse(text).parcels.isEmpty, text)
        }
    }
    @MainActor func testImportAndAssign() throws {
        let db = try Library(inMemory: true)
        let input = "【中通】已到东门驿站，取件码 1-123、2-456。\r\n\r\n快递取件码 1-123\n\n无效段落"
        let now = Date()
        let result = try db.receive(input, at: now)
        XCTAssertEqual(result.added.count, 3)
        XCTAssertEqual(result.failed.count, 1)
        XCTAssertEqual(try db.receive(input, at: now).repeated.count, 3)
        XCTAssertEqual(db.preferences.total, 3)
        XCTAssertEqual(db.stations.map(\.name), ["东门驿站", ""])
        let unknown = try XCTUnwrap(db.pending.first(where: { $0.station.isEmpty }))
        XCTAssertThrowsError(try db.assign(unknown, to: "东门驿站"))
        try db.assign(unknown, to: "东门驿站A")
        XCTAssertEqual(db.stations.count, 2)
        try db.remove([], clear: true)
        XCTAssertTrue(db.parcels.isEmpty)
        XCTAssertEqual(db.preferences.total, 0)
    }
    @MainActor func testLifecycle() throws {
        let db = try Library(demo: true)
        XCTAssertEqual(db.stations.map(\.name), ["东门驿站", "西门快递柜"])
        XCTAssertEqual(db.stations.first?.parcels.map(\.code), ["3-206", "7-125", "5-308"])
        let batch = Set(try XCTUnwrap(db.stations.first).parcels.map(\.id))
        let now = Date()
        try db.change(batch, to: .picked, now: now)
        XCTAssertEqual(db.pending.count, 1)
        XCTAssertEqual(db.archived.count, 3)
        try db.change(batch, to: .pending)
        XCTAssertEqual(db.pending.count, 4)
        try db.change(batch, to: .returned, now: now)
        try db.prune(now: Calendar.current.date(byAdding: .day, value: 29, to: now)!)
        XCTAssertEqual(db.archived.count, 3)
        try db.prune(now: Calendar.current.date(byAdding: .day, value: 30, to: now)!)
        XCTAssertTrue(db.archived.isEmpty)
        XCTAssertEqual(db.pending.count, 1)
    }
    @MainActor func testReminderGrouping() throws {
        let db = try Library(inMemory: true)
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date())
        let result = try db.receive("已到北门驿站，取件码 1-222、2-123", at: now)
        let plan = Notice.plan(db.pending, days: 3, now: now)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan.values.first, 2)
        let fire = try XCTUnwrap(plan.keys.first?.fireDate)
        XCTAssertEqual(calendar.component(.hour, from: fire), 9)
        XCTAssertEqual(calendar.dateComponents([.day], from: now, to: fire).day, 2)
        try db.change(Set(result.added), to: .picked)
        XCTAssertTrue(Notice.plan(db.parcels, days: 3, now: now).isEmpty)
    }

    @MainActor func testReopenStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("test.store")
        let now = Date()
        let sms = "【中通快递】您的快递已到东门驿站，请凭 3-207 取件。"
        do {
            let db = try Library(storeURL: store)
            let report = try db.receive(sms, at: now, forwarded: true)
            try db.change(Set(report.added), to: .picked)
            try db.commit { db.preferences.addresses["东门驿站"] = "北街 1 号" }
        }
        let reopened = try Library(storeURL: store)
        XCTAssertEqual(reopened.preferences.total, 1)
        XCTAssertEqual(reopened.preferences.addresses["东门驿站"], "北街 1 号")
        XCTAssertNotNil(reopened.preferences.lastForward)
        XCTAssertEqual(reopened.archived.map(\.code), ["3-207"])
        XCTAssertEqual(try reopened.receive(sms, at: now).repeated.count, 1)
        try reopened.remove([], clear: true)
        let empty = try Library(storeURL: store)
        XCTAssertTrue(empty.parcels.isEmpty)
        XCTAssertNil(empty.preferences.lastForward)
        XCTAssertTrue(empty.preferences.addresses.isEmpty)
    }
}
