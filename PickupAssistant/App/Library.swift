import Foundation
import Observation
import SwiftData

enum ParcelState: String {
    case pending = "待取"
    case picked = "已取"
    case expired = "已过期"
    case returned = "已退回"
}

@Model final class Parcel {
    @Attribute(.unique) var id: UUID
    var station: String
    var code: String
    var carrier: String
    var arrival: Date
    var original: String
    var sequence: Int
    var stateName: String
    var archived: Date?
    var pending: Bool { archived == nil }
    init(_ item: Incoming, at date: Date, sequence: Int) {
        id = UUID()
        station = item.station
        code = item.code
        carrier = item.carrier
        original = item.original
        arrival = date
        self.sequence = sequence
        stateName = ParcelState.pending.rawValue
    }
}

@Model final class Preferences {
    var total = 0
    var reminderDays = 3
    var reminders = false
    var lastForward: Date?
    var lastUnrecognizedForward: Date?
    var addresses: [String: String] = [:]
    init() {}
}

struct Station: Identifiable {
    let name: String
    let parcels: [Parcel]
    var id: String { name }
    var title: String { name.isEmpty ? "未分类" : name }
    static func group(_ list: [Parcel]) -> [Station] {
        let sorted = list.sorted { a, b in
            a.arrival == b.arrival ? a.sequence > b.sequence : a.arrival > b.arrival
        }
        return Dictionary(grouping: sorted, by: \.station).map { Station(name: $0.key, parcels: $0.value) }
            .sorted { a, b in
                if a.name.isEmpty != b.name.isEmpty { return !a.name.isEmpty }
                if a.parcels.count != b.parcels.count { return a.parcels.count > b.parcels.count }
                if a.parcels[0].arrival != b.parcels[0].arrival {
                    return a.parcels[0].arrival > b.parcels[0].arrival
                }
                return a.name < b.name
            }
    }
}

struct Report {
    var added: [UUID] = []
    var repeated: [UUID] = []
    var failed: [String] = []
    var ids: [UUID] { added.isEmpty ? repeated : added }
    var summary: String { "已导入 \(added.count) 件，已存在 \(repeated.count) 件，无法识别 \(failed.count) 段" }
}

private struct ParcelKey: Hashable {
    let place: String
    let code: String
    let day: Date
    init(_ station: String, _ code: String, _ arrival: Date) {
        place = station
        self.code = code
        day = Calendar.current.startOfDay(for: arrival)
    }
}

@MainActor @Observable final class Library {
    static let live = Result { try Library() }
    let context: ModelContext
    let preferences: Preferences
    private(set) var parcels: [Parcel]
    let demo: Bool
    private(set) var revision = 0
    var forwardStatus: String {
        if preferences.lastUnrecognizedForward != nil { return "收到短信，未识别到码" }
        if let date = preferences.lastForward { return "最近识别 " + date.display }
        return "去设置"
    }
    var pending: [Parcel] { parcels.filter(\.pending) }
    var stations: [Station] { Station.group(pending) }
    var archived: [Parcel] { parcels.filter { !$0.pending }.sorted { $0.archived! > $1.archived! } }

    init(inMemory: Bool = false, demo: Bool = false, storeURL: URL? = nil) throws {
        self.demo = demo
        let config: ModelConfiguration
        if let storeURL {
            config = ModelConfiguration(url: storeURL, cloudKitDatabase: .none)
        } else {
            config = ModelConfiguration(isStoredInMemoryOnly: inMemory || demo, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(for: Parcel.self, Preferences.self, configurations: config)
        let db = ModelContext(container)
        db.autosaveEnabled = false
        context = db
        let settings = try db.fetch(FetchDescriptor<Preferences>()).first ?? Preferences()
        if settings.modelContext == nil { db.insert(settings) }
        preferences = settings
        parcels = try db.fetch(FetchDescriptor<Parcel>())
        try db.save()
        try prune()
        if demo { try seed() }
    }

    func commit(_ edit: () -> Void) throws {
        let previous = parcels
        edit()
        do {
            try context.save()
            revision += 1
        } catch {
            context.rollback()
            parcels = previous
            throw error
        }
    }

    @discardableResult
    func receive(_ input: String, at time: Date, forwarded: Bool = false) throws -> Report {
        try receive(MessageParser.parse(input), at: time, forwarded: forwarded)
    }

    func receive(_ parsed: ParsedBatch, at time: Date, forwarded: Bool) throws -> Report {
        var report = Report(failed: parsed.failures)
        guard !forwarded || parsed.hasPickupCandidate else { return report }
        var seen: [ParcelKey: UUID] = [:]
        for p in parcels { seen[ParcelKey(p.station, p.code, p.arrival)] = p.id }
        try commit {
            for item in parsed.parcels {
                let key = ParcelKey(item.station, item.code, time)
                if let existing = seen[key] {
                    report.repeated.append(existing)
                    continue
                }
                preferences.total += 1
                let p = Parcel(item, at: time, sequence: preferences.total)
                context.insert(p)
                parcels.append(p)
                seen[key] = p.id
                report.added.append(p.id)
            }
            if forwarded {
                if report.ids.isEmpty {
                    preferences.lastUnrecognizedForward = .now
                } else {
                    preferences.lastUnrecognizedForward = nil
                    preferences.lastForward = .now
                }
            }
        }
        return report
    }

    func assign(_ parcel: Parcel, to name: String) throws {
        let station = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !station.isEmpty else { throw LibraryProblem.emptyName }
        let key = ParcelKey(station, parcel.code, parcel.arrival)
        guard !parcels.contains(where: { $0.id != parcel.id && ParcelKey($0.station, $0.code, $0.arrival) == key })
        else { throw LibraryProblem.duplicate }
        try commit { parcel.station = station }
    }

    func change(_ ids: Set<UUID>, to state: ParcelState, now: Date = .now) throws {
        try commit {
            for p in parcels where ids.contains(p.id) {
                p.stateName = state.rawValue
                p.archived = state == .pending ? nil : now
            }
        }
    }

    func remove(_ ids: Set<UUID>, clear: Bool = false) throws {
        try commit {
            let removed = parcels.filter { clear || ids.contains($0.id) }
            parcels.removeAll { clear || ids.contains($0.id) }
            for parcel in removed { context.delete(parcel) }
            if clear {
                preferences.total = 0
                preferences.addresses = [:]
                preferences.lastForward = nil
                preferences.lastUnrecognizedForward = nil
                preferences.reminderDays = 3
                preferences.reminders = false
            }
        }
    }

    func prune(now: Date = .now) throws {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: now) else { return }
        let expired = archived.filter { $0.archived! <= cutoff }
        if !expired.isEmpty { try remove(Set(expired.map(\.id))) }
    }

    private func seed() throws {
        let calendar = Calendar.current
        for (name, code, carrier, hour, minute, offset) in [
            ("东门驿站", "3-206", "中通快递", 14, 20, 0), ("东门驿站", "7-125", "圆通速递", 12, 5, 0),
            ("东门驿站", "5-308", "顺丰速运", 18, 40, -1), ("西门快递柜", "682419", "京东快递", 11, 30, 0),
        ] {
            let day = calendar.date(byAdding: .day, value: offset, to: Date())!
            let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
            try receive("【\(carrier)】您的快递已到\(name)，请凭 \(code) 取件。", at: date)
        }
    }
}

enum LibraryProblem: LocalizedError {
    case emptyName, duplicate
    var errorDescription: String? {
        switch self {
        case .emptyName: "请输入驿站名称"
        case .duplicate: "该驿站已存在同日同码的包裹，请核对原文。"
        }
    }
}
