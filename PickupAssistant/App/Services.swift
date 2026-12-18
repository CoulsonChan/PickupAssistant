import AppIntents
import Foundation
import UserNotifications

struct Notice: Hashable {
    let station: String
    let fireDate: Date

    static func plan(_ items: [Parcel], days: Int, now: Date = .now, calendar: Calendar = .current) -> [Notice:
        Int]
    {
        var counts: [Notice: Int] = [:]
        for item in items where item.pending {
            let start = calendar.startOfDay(for: item.arrival)
            guard let day = calendar.date(byAdding: .day, value: max(0, days - 1), to: start),
                let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)
            else { continue }
            let trigger = max(nine, item.arrival.addingTimeInterval(60))
            if trigger > now {
                counts[Notice(station: item.station, fireDate: trigger), default: 0] += 1
            }
        }
        return counts
    }
}

@MainActor enum Reminders {
    private static var generation = 0
    static func update(_ library: Library) async throws {
        guard !library.demo else { return }
        generation += 1
        let token = generation
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard library.preferences.reminders else { return }
        let plan = Notice.plan(library.pending, days: library.preferences.reminderDays)
        for (notice, number) in plan.sorted(by: { $0.key.fireDate < $1.key.fireDate }).prefix(60) {
            if token != generation { return }
            let content = UNMutableNotificationContent()
            content.title = "取件提醒"
            let name = notice.station.isEmpty ? "未分类" : notice.station
            content.body = "\(name)还有 \(number) 件包裹待取"
            content.sound = .default
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: notice.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
            try await center.add(request)
            if token != generation {
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                return
            }
        }
    }
}

enum PickupShortcut {
    private struct Release: Decodable {
        let link: String?
        let keywords: [String]?
    }
    private static let release: Release? = {
        guard #available(iOS 27, *),
            let url = Bundle.main.url(forResource: "Release", withExtension: "json", subdirectory: "Shortcut27"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(Release.self, from: data)
    }()
    // Describe only the bundled template. iOS doesn't report which triggers a person enabled.
    static var keywords: [String] { release?.keywords ?? ["取"] }
    static var multiple: Bool { hasRule && keywords.count > 1 }
    static let legacyName = "取件助手自动导入"
    static let automationName = "取件助手短信自动化"
    static let automationFile: URL? = {
        guard #available(iOS 27, *) else { return nil }
        return Bundle.main.url(forResource: automationName, withExtension: "shortcut", subdirectory: "Shortcut27")
    }()
    static let shareURL: URL? = {
        guard #available(iOS 27, *),
            Bundle.main.url(forResource: "Published", withExtension: "plist", subdirectory: "Shortcut27") != nil,
            let link = release?.link,
            link.range(of: #"^https://www\.icloud\.com/shortcuts/[0-9a-fA-F]{32}$"#, options: .regularExpression) != nil
        else { return nil }
        return URL(string: link)
    }()
    static var hasRule: Bool { shareURL != nil || automationFile != nil }
    static var name: String { hasRule ? automationName : legacyName }
    static let lastCheck = "pickup.shortcut.auto.lastCheck"
    private static let pending = "pickup.shortcut.pending"
    private static let prefix = "PickupAssistant-ConnectionCheck/"
    static var file: URL? { hasRule ? automationFile : Bundle.main.url(forResource: legacyName, withExtension: "shortcut") }
    static var setupURL: URL? {
        if #available(iOS 27, *) {
            var url = URLComponents()
            url.scheme = "shortcuts"
            url.host = "open-shortcut"
            url.queryItems = [URLQueryItem(name: "name", value: name)]
            return url.url
        }
        return URL(string: "shortcuts://")
    }

    // Only a unique, non-personal test value goes through the URL scheme.
    static func checkURL(defaults: UserDefaults = .standard) -> URL? {
        guard !hasRule else { return nil }
        let token = prefix + UUID().uuidString
        var url = URLComponents()
        url.scheme = "shortcuts"
        url.host = "run-shortcut"
        url.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: token),
        ]
        defaults.set(token, forKey: pending)
        return url.url
    }

    static func handleCheck(_ input: String, defaults: UserDefaults = .standard) -> String? {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix(prefix), UUID(uuidString: String(token.dropFirst(prefix.count))) != nil else {
            return nil
        }
        guard token == defaults.string(forKey: pending) else { return "连接测试已过期，请重试" }
        defaults.removeObject(forKey: pending)
        defaults.set(Date.now.timeIntervalSince1970, forKey: lastCheck)
        return "连接成功，请返回取件助手设置短信自动化"
    }
}

struct ImportPickupIntent: AppIntent {
    static var title: LocalizedStringResource = "导入取件短信"
    static var description = IntentDescription("将“快捷指令输入”的信息正文传给取件助手，自动识别取件码并在本机去重。")
    static var openAppWhenRun = false
    @Parameter(title: "短信内容", inputConnectionBehavior: .connectToPreviousIntentResult)
    var message: String
    static var parameterSummary: some ParameterSummary { Summary("导入取件短信 \(\.$message)") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        if let result = PickupShortcut.handleCheck(message) { return .result(value: result) }
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .result(value: "请在信息自动化中选择取件助手，或从 App 发起连接测试")
        }
        let parsed = MessageParser.parse(message)
        guard parsed.hasPickupCandidate else { return .result(value: "") }
        let library = try Library.live.get()
        try library.prune()
        let report = try library.receive(parsed, at: .now, forwarded: true)
        guard !report.ids.isEmpty else { return .result(value: "") }
        do { try await Reminders.update(library) } catch { return .result(value: report.summary + "，提醒未能更新") }
        return .result(value: report.summary)
    }
}
