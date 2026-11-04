import AppKit

final class ReminderController: NSObject {
    var onUpdate: (() -> Void)?
    private(set) var state = ReminderState(archive: .load())
    private(set) var snapshot: ChestSnapshot?
    private(set) var gameRunning = false
    private(set) var status = "正在检查游戏状态…"
    private let reader = ChestSnapshotReader()
    private let overlay = ChestOverlay()
    private var timer: Timer?
    private var suspensions: Set<String> = []
    private var activity: NSObjectProtocol?
    private var usableKinds: Set<ChestKind> = []
    private var saved = ReminderArchive.load()
    private let menuStatus = NSMenuItem(title: "宝箱：等待游戏状态", action: nil, keyEquivalent: "")
    private let menuToggle = NSMenuItem(title: "宝箱提醒", action: nil, keyEquivalent: "")
    private let menuSnooze = NSMenuItem(title: "10 分钟后再提醒", action: nil, keyEquivalent: "")
    private let menuDismiss = NSMenuItem(title: "本轮不再提醒", action: nil, keyEquivalent: "")
    private let menuQuiet = NSMenuItem(title: "安静一小时", action: nil, keyEquivalent: "")

    var settings: ReminderSettings { state.archive.settings }
    var hasReadyChest: Bool { !state.visibleReadyKinds.isEmpty }
    var keepsRunning: Bool { settings.monitorsAnything }
    var isQuiet: Bool { state.archive.quietUntil.map { $0 > Date() } ?? false }
    var quietDescription: String {
        guard isQuiet, let until = state.archive.quietUntil else { return "" }
        let formatter = DateFormatter(); formatter.dateFormat = "HH:mm"
        return " · 安静至 " + formatter.string(from: until)
    }

    func start() {
        tick()
        timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func stop() {
        timer?.invalidate(); timer = nil
        overlay.close()
        if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
    }

    func setSuspended(_ suspended: Bool, reason: String) {
        if suspended { suspensions.insert(reason) } else { suspensions.remove(reason) }
        if !suspensions.isEmpty { overlay.close(); state.suspend() }
        tick()
    }

    func screensChanged() { overlay.close() }

    func updateSettings(_ settings: ReminderSettings) {
        state.archive.settings = settings
        overlay.close()
        persist()
        tick()
    }

    func preview(_ kinds: [ChestKind]) {
        guard suspensions.isEmpty else { return }
        overlay.show(kinds, allScreens: settings.allScreens, sound: settings.sound, strength: settings.effectiveStrength)
    }

    func timerText(_ kind: ChestKind) -> String {
        guard gameRunning, let snapshot else { return "等待游戏" }
        guard status == "正在监测" else { return "等待更新" }
        guard usableKinds.contains(kind), let seconds = snapshot.seconds[kind] else { return "等待更新" }
        return seconds == 0 ? "时间到" : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func tick() {
        let now = Date()
        let game = NSRunningApplication.runningApplications(withBundleIdentifier: ChestSnapshot.gameID)
            .first { !$0.isTerminated }
        gameRunning = game != nil
        let sample = reader.read(at: now)
        snapshot = sample
        let active = suspensions.isEmpty
        usableKinds = Set(ChestKind.allCases.filter {
            state.canUse($0, snapshot: sample, now: now, gameLaunchedAt: game?.launchDate)
        })
        if !active { status = "已暂停：等待解锁或唤醒" }
        else if !gameRunning { status = "等待 Bongo Cat 运行" }
        else if usableKinds.isEmpty { status = sample.problem ?? "等待游戏保存最新状态" }
        else { status = "正在监测" }
        let due = state.observe(sample, now: now, gameRunning: gameRunning,
                                gameLaunchedAt: game?.launchDate, sessionActive: active)
        if !due.isEmpty { overlay.show(due, allScreens: settings.allScreens, sound: settings.sound, strength: settings.effectiveStrength) }
        persist()
        // Keep a hidden menu-bar helper timely without preventing idle sleep.
        if settings.monitorsAnything && gameRunning && active {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                 reason: "Bongo Tap 正在等待宝箱提醒")
            }
        } else if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        refreshMenu()
        onUpdate?()
    }

    private func persist() {
        guard saved != state.archive else { return }
        state.archive.save()
        saved = state.archive
    }

    func addMenuItems(to menu: NSMenu) {
        menuStatus.isEnabled = false
        menu.addItem(menuStatus)
        for (item, action) in [(menuToggle, #selector(toggle)), (menuSnooze, #selector(snooze)),
                               (menuDismiss, #selector(dismiss)), (menuQuiet, #selector(toggleQuiet))] {
            item.target = self; item.action = action; menu.addItem(item)
        }
        refreshMenu()
    }

    private func refreshMenu() {
        menuToggle.state = settings.enabled ? .on : .off
        menuStatus.title = settings.enabled
            ? "普通 \(timerText(.normal)) · 表情 \(timerText(.emote))" : "宝箱提醒已关闭"
        menuSnooze.isEnabled = hasReadyChest
        menuDismiss.isEnabled = hasReadyChest
        menuQuiet.title = isQuiet ? "恢复提醒" : "安静一小时"
    }

    @objc private func toggle() { var value = settings; value.enabled.toggle(); updateSettings(value) }
    @objc func snooze() { state.snooze(at: Date()); overlay.close(); persist(); onUpdate?() }
    @objc func dismiss() { state.dismiss(); overlay.close(); persist(); onUpdate?() }
    @objc func toggleQuiet() {
        state.archive.quietUntil = isQuiet ? nil : Date().addingTimeInterval(3600)
        overlay.close(); persist(); tick()
    }
}
