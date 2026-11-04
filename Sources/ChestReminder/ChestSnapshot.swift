import Foundation
import CoreFoundation

enum ChestKind: String, Codable, CaseIterable {
    case normal, emote
    var title: String { self == .normal ? "普通宝箱" : "表情宝箱" }
    var timerKey: String { self == .normal ? "TIME_LEFT" : "EMOTE_CHEST_TIME_LEFT" }
}

struct ChestSnapshot {
    static let gameID = "com.Irox-Games.BongoCat"
    static let maximumAge: TimeInterval = 90
    let observedAt: Date
    let modifiedAt: Date?
    var seconds: [ChestKind: Int] = [:]
    var problem: String?

    func isFresh(at now: Date, gameLaunchedAt: Date?) -> Bool {
        guard let modifiedAt, problem == nil else { return false }
        let age = now.timeIntervalSince(modifiedAt)
        guard (-2...Self.maximumAge).contains(age), abs(now.timeIntervalSince(observedAt)) < 10 else { return false }
        // A previous process's saved zero must not announce a new game's chest.
        return gameLaunchedAt.map { modifiedAt >= $0.addingTimeInterval(-2) } ?? true
    }

    static func decode(_ data: Data, observedAt: Date, modifiedAt: Date?) throws -> ChestSnapshot {
        guard let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        var snapshot = ChestSnapshot(observedAt: observedAt, modifiedAt: modifiedAt)
        for kind in ChestKind.allCases {
            guard let number = values[kind.timerKey] as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
                  number.doubleValue.rounded() == number.doubleValue,
                  (0...1800).contains(number.doubleValue) else { continue }
            snapshot.seconds[kind] = number.intValue
        }
        return snapshot
    }
}

struct ChestSnapshotReader {
    var url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/\(ChestSnapshot.gameID).plist")

    /// Read persisted bytes without CFPreferences caching or writes to the game.
    /// An incomplete/invalid read remains unknown; it can never become zero.
    func read(at now: Date = Date()) -> ChestSnapshot {
        do {
            let before = try FileManager.default.attributesOfItem(atPath: url.path)
            let bytes = try Data(contentsOf: url)
            let after = try FileManager.default.attributesOfItem(atPath: url.path)
            guard before[.modificationDate] as? Date == after[.modificationDate] as? Date,
                  before[.size] as? Int == after[.size] as? Int else {
                return ChestSnapshot(observedAt: now, modifiedAt: nil, problem: "游戏状态正在更新")
            }
            return try ChestSnapshot.decode(bytes, observedAt: now, modifiedAt: after[.modificationDate] as? Date)
        } catch {
            return ChestSnapshot(observedAt: now, modifiedAt: nil, problem: "等待游戏保存状态")
        }
    }
}
