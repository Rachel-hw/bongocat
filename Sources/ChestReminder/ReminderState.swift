import Foundation

enum ReminderStrength: Int, Codable, CaseIterable {
    case soft, balanced, strong
    var title: String { ["柔和", "标准", "明显"][rawValue] }
    var band: CGFloat { [110, 160, 220][rawValue] }
    var opacity: CGFloat { [0.35, 0.55, 0.78][rawValue] }
    var wash: CGFloat { [0, 0.025, 0.07][rawValue] }
}

struct ReminderSettings: Codable, Equatable {
    var enabled = true
    var normal = true
    var emote = true
    var sound = false
    var allScreens = false
    var followup = true
    // Optional to preserve archives made before strength was configurable.
    var strength: ReminderStrength?
    var effectiveStrength: ReminderStrength { strength ?? .strong }

    func includes(_ kind: ChestKind) -> Bool { enabled && (kind == .normal ? normal : emote) }
    var monitorsAnything: Bool { enabled && (normal || emote) }
}

struct ReminderCycle: Codable, Equatable {
    var ready = false
    var firstReminder: Date?
    var followupSent = false
    var dismissed = false
    var snoozedUntil: Date?
    var readySourceRevision: Date?
    var readyGameLaunch: Date?
}

struct ReminderArchive: Codable, Equatable {
    var settings = ReminderSettings()
    var cycles: [String: ReminderCycle] = [:]
    var quietUntil: Date?

    static let key = "chestReminder.v1"
    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let bytes = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(Self.self, from: bytes) else {
            return Self()
        }
        return saved
    }
    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

/// Time-based policy separated from panels and filesystem reads. Persist only
/// cycle transitions, so restarting cannot replay an already delivered reminder.
struct ReminderState {
    var archive = ReminderArchive()
    private(set) var readyKinds: Set<ChestKind> = []
    private var zeroSince: [ChestKind: Date] = [:]

    init(archive: ReminderArchive = ReminderArchive()) { self.archive = archive }

    mutating func suspend() {
        zeroSince.removeAll()
        readyKinds.removeAll()
    }

    mutating func observe(_ snapshot: ChestSnapshot, now: Date, gameRunning: Bool,
                          gameLaunchedAt: Date?, sessionActive: Bool) -> [ChestKind] {
        guard gameRunning, sessionActive else {
            suspend()
            return []
        }
        var due: [ChestKind] = []
        for kind in ChestKind.allCases {
            guard canUse(kind, snapshot: snapshot, now: now, gameLaunchedAt: gameLaunchedAt),
                  let seconds = snapshot.seconds[kind] else {
                zeroSince[kind] = nil
                readyKinds.remove(kind)
                continue
            }
            if seconds > 0 {
                zeroSince[kind] = nil
                readyKinds.remove(kind)
                archive.cycles[kind.rawValue] = ReminderCycle()
                continue
            }
            // Require two observations separated by time, even after resuming.
            guard let firstZero = zeroSince[kind], now.timeIntervalSince(firstZero) >= 1 else {
                if zeroSince[kind] == nil { zeroSince[kind] = now }
                continue
            }
            readyKinds.insert(kind)
            var cycle = archive.cycles[kind.rawValue] ?? ReminderCycle()
            cycle.ready = true
            cycle.readySourceRevision = snapshot.modifiedAt
            cycle.readyGameLaunch = gameLaunchedAt
            defer { archive.cycles[kind.rawValue] = cycle }
            guard archive.settings.includes(kind), !cycle.dismissed,
                  archive.quietUntil.map({ now >= $0 }) ?? true else { continue }
            if let snooze = cycle.snoozedUntil {
                guard now >= snooze else { continue }
                cycle.snoozedUntil = nil
                cycle.firstReminder = cycle.firstReminder ?? now
                cycle.followupSent = true
                due.append(kind)
            } else if cycle.firstReminder == nil {
                cycle.firstReminder = now
                due.append(kind)
            } else if archive.settings.followup, !cycle.followupSent,
                      now.timeIntervalSince(cycle.firstReminder!) >= 300 {
                cycle.followupSent = true
                due.append(kind)
            }
        }
        return due
    }

    func canUse(_ kind: ChestKind, snapshot: ChestSnapshot, now: Date, gameLaunchedAt: Date?) -> Bool {
        guard snapshot.problem == nil, snapshot.seconds[kind] != nil,
              abs(now.timeIntervalSince(snapshot.observedAt)) < 10 else { return false }
        if snapshot.isFresh(at: now, gameLaunchedAt: gameLaunchedAt) { return true }
        // A finished timer need not be written again. Preserve a zero that was
        // already confirmed from a fresh save in THIS game process. A stale zero
        // from a different process/file revision cannot start a reminder cycle.
        guard snapshot.seconds[kind] == 0, let launch = gameLaunchedAt,
              let revision = snapshot.modifiedAt, revision <= now.addingTimeInterval(2),
              let cycle = archive.cycles[kind.rawValue], cycle.ready,
              cycle.readyGameLaunch == launch, cycle.readySourceRevision == revision else { return false }
        return true
    }

    var visibleReadyKinds: [ChestKind] {
        ChestKind.allCases.filter { readyKinds.contains($0) && archive.settings.includes($0) }
    }

    mutating func snooze(at now: Date) {
        for kind in visibleReadyKinds {
            archive.cycles[kind.rawValue]?.snoozedUntil = now.addingTimeInterval(600)
            archive.cycles[kind.rawValue]?.dismissed = false
        }
    }

    mutating func dismiss() {
        for kind in visibleReadyKinds {
            archive.cycles[kind.rawValue]?.dismissed = true
            archive.cycles[kind.rawValue]?.snoozedUntil = nil
        }
    }
}
