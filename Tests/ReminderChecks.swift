import Foundation

enum ReminderChecks {
    static func run() {
        var checks = 0
        func check(_ value: Bool, _ reason: String) { precondition(value, reason); checks += 1 }
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        func sample(_ offset: TimeInterval, _ normal: Int? = 0, _ emote: Int? = 0, age: TimeInterval = 0) -> ChestSnapshot {
            let now = base.addingTimeInterval(offset)
            var value = ChestSnapshot(observedAt: now, modifiedAt: now.addingTimeInterval(-age))
            value.seconds[.normal] = normal; value.seconds[.emote] = emote
            return value
        }
        func observe(_ state: inout ReminderState, _ sample: ChestSnapshot,
                     running: Bool = true, active: Bool = true) -> [ChestKind] {
            state.observe(sample, now: sample.observedAt, gameRunning: running,
                          gameLaunchedAt: base.addingTimeInterval(-1000), sessionActive: active)
        }
        var state = ReminderState()
        check(observe(&state, sample(0)).isEmpty, "one zero must not trigger")
        check(observe(&state, sample(0)).isEmpty, "duplicate same-tick read must not trigger")
        check(observe(&state, sample(2)) == [.normal, .emote], "simultaneous timers must merge")
        check(observe(&state, sample(4)).isEmpty, "same cycle must not repeat each poll")
        let bytes = try! JSONEncoder().encode(state.archive)
        var restarted = ReminderState(archive: try! JSONDecoder().decode(ReminderArchive.self, from: bytes))
        check(observe(&restarted, sample(10)).isEmpty && observe(&restarted, sample(12)).isEmpty,
              "restart must preserve delivered reminders")
        check(observe(&restarted, sample(301)).isEmpty, "followup must wait five minutes after delivery")
        check(observe(&restarted, sample(302)) == [.normal, .emote], "one followup is due")
        check(observe(&restarted, sample(900)).isEmpty, "followup must not repeat indefinitely")
        check(observe(&restarted, sample(902, 1800, 0)).isEmpty, "new cooldown must reset just one cycle")
        check(!restarted.readyKinds.contains(.normal) && restarted.readyKinds.contains(.emote), "independent readiness")
        check(observe(&restarted, sample(2702, 0, 0)).isEmpty, "new cycle still requires confirmation")
        check(observe(&restarted, sample(2704, 0, 0)) == [.normal], "only new cycle should announce")

        var unchangedZero = ReminderState()
        _ = observe(&unchangedZero, sample(0))
        _ = observe(&unchangedZero, sample(2))
        let confirmedArchive = try! JSONEncoder().encode(unchangedZero.archive)
        unchangedZero = ReminderState(archive: try! JSONDecoder().decode(ReminderArchive.self, from: confirmedArchive))
        check(observe(&unchangedZero, sample(300, age: 298)).isEmpty, "confirmed zero still debounces after restart")
        check(observe(&unchangedZero, sample(302, age: 300)) == [.normal, .emote],
              "unchanged confirmed zero must allow followup without another disk write")
        check(!unchangedZero.canUse(.normal, snapshot: sample(304, age: 302), now: base.addingTimeInterval(304),
                                   gameLaunchedAt: base.addingTimeInterval(10)), "zero trust must not cross game processes")
        check(!unchangedZero.canUse(.normal, snapshot: sample(304, age: 301), now: base.addingTimeInterval(304),
                                   gameLaunchedAt: base.addingTimeInterval(-1000)), "unknown stale file revision must not inherit trust")
        check(!unchangedZero.canUse(.normal, snapshot: sample(304, 60, 0, age: 302), now: base.addingTimeInterval(304),
                                   gameLaunchedAt: base.addingTimeInterval(-1000)), "positive countdown must never inherit zero trust")

        var invalid = ReminderState()
        for offset in [0.0, 2.0] {
            check(observe(&invalid, sample(offset, age: 91)).isEmpty, "old data must not trigger")
            check(observe(&invalid, sample(offset, age: -10)).isEmpty, "future timestamp must not trigger")
            check(observe(&invalid, sample(offset), running: false).isEmpty, "closed game must not trigger")
            check(observe(&invalid, sample(offset), active: false).isEmpty, "sleep/lock must not trigger")
            check(observe(&invalid, sample(offset, nil, nil)).isEmpty, "missing timers must not become zero")
        }
        check(observe(&invalid, sample(4)).isEmpty && observe(&invalid, sample(6)) == [.normal, .emote],
              "fresh recovery must confirm, then deliver once")
        check(observe(&invalid, sample(600), active: false).isEmpty, "suspended followup stays pending")
        check(observe(&invalid, sample(602)).isEmpty && observe(&invalid, sample(604)) == [.normal, .emote],
              "wake confirms and merges missed followups")
        check(observe(&invalid, sample(606)).isEmpty, "wake must not burst reminders")
        let previousProcess = sample(10, age: 10)
        check(!previousProcess.isFresh(at: base.addingTimeInterval(10), gameLaunchedAt: base.addingTimeInterval(8)),
              "previous process's save is not current readiness")

        var choices = ReminderState()
        choices.archive.settings.normal = false
        _ = observe(&choices, sample(0))
        check(observe(&choices, sample(2)) == [.emote], "per-kind toggle must filter notifications")
        choices.archive.settings.normal = true
        check(observe(&choices, sample(4)) == [.normal], "disabled kinds must not consume their reminder")
        choices.snooze(at: base.addingTimeInterval(5))
        check(observe(&choices, sample(400)).isEmpty, "snooze suppresses automatic followup")
        check(observe(&choices, sample(605)) == [.normal, .emote], "explicit snooze delivers once")
        check(observe(&choices, sample(1000)).isEmpty, "snooze replaces automatic followup")
        choices.dismiss()
        check(observe(&choices, sample(1100)).isEmpty, "dismissed cycle cannot remind")
        check(choices.visibleReadyKinds.count == 2, "dismiss keeps menu badge until next cooldown")
        choices.archive.settings.enabled = false
        check(choices.visibleReadyKinds.isEmpty, "disabled reminders hide badge")
        _ = observe(&choices, sample(1200, 1800, 1800))
        choices.archive.settings.enabled = true
        _ = observe(&choices, sample(3000))
        check(observe(&choices, sample(3002)) == [.normal, .emote], "dismiss must not leak into next cycle")

        var meeting = ReminderState()
        meeting.archive.quietUntil = base.addingTimeInterval(3600)
        _ = observe(&meeting, sample(0))
        check(observe(&meeting, sample(2)).isEmpty, "meeting quiet period suppresses initial reminder")
        check(meeting.visibleReadyKinds.count == 2, "quiet mode still monitors timers")
        let meetingData = try! JSONEncoder().encode(meeting.archive)
        var meetingRestart = ReminderState(archive: try! JSONDecoder().decode(ReminderArchive.self, from: meetingData))
        _ = observe(&meetingRestart, sample(3598))
        check(observe(&meetingRestart, sample(3600)) == [.normal, .emote], "quiet expiry delivers a merged reminder")
        check(observe(&meetingRestart, sample(3602)).isEmpty, "quiet expiry must not burst")
        let legacyArchive = #"{"settings":{"enabled":true,"normal":true,"emote":true,"sound":false,"allScreens":false,"followup":true},"cycles":{}}"#
        check((try! JSONDecoder().decode(ReminderArchive.self, from: Data(legacyArchive.utf8))).quietUntil == nil,
              "adding quiet mode must preserve older archives")
        check((try! JSONDecoder().decode(ReminderArchive.self, from: Data(legacyArchive.utf8))).settings.effectiveStrength == .strong,
              "older settings must migrate without losing existing choices")
        var strengthSettings = ReminderSettings()
        strengthSettings.strength = .soft
        check((try! JSONDecoder().decode(ReminderSettings.self, from: JSONEncoder().encode(strengthSettings))).effectiveStrength == .soft,
              "chosen strength survives restart")

        let malformed: [String: Any] = ["TIME_LEFT": true, "EMOTE_CHEST_TIME_LEFT": -1]
        let malformedData = try! PropertyListSerialization.data(fromPropertyList: malformed, format: .binary, options: 0)
        let decoded = try! ChestSnapshot.decode(malformedData, observedAt: base, modifiedAt: base)
        check(decoded.seconds.isEmpty, "booleans and out-of-range timers are unknown")
        let partial = try! PropertyListSerialization.data(fromPropertyList: ["TIME_LEFT": 0, "EMOTE_CHEST_TIME_LEFT": 1.5], format: .binary, options: 0)
        let one = try! ChestSnapshot.decode(partial, observedAt: base, modifiedAt: base)
        check(one.seconds[.normal] == 0 && one.seconds[.emote] == nil, "invalid one kind must not invalidate its sibling")
        let missing = ChestSnapshotReader(url: URL(fileURLWithPath: "/tmp/bongo-tap-nonexistent-\(UUID().uuidString)")).read(at: base)
        check(missing.problem != nil && missing.seconds.isEmpty, "missing file must stay unknown")
        check(!sample(0).isFresh(at: base.addingTimeInterval(12), gameLaunchedAt: nil), "old observations must expire too")
        print("PASS: \(checks) reminder checks; freshness, cycles, restart, sleep, per-kind settings, snooze and malformed data; no visible reminders.")
    }
}
