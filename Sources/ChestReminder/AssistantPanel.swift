import AppKit

final class AssistantPanel: NSView {
    private let controller: ReminderController
    private let status = NSTextField(labelWithString: "")
    private let normalTime = NSTextField(labelWithString: "—")
    private let emoteTime = NSTextField(labelWithString: "—")
    private let enable = NSButton(checkboxWithTitle: "开启宝箱提醒", target: nil, action: nil)
    private let normal = NSButton(checkboxWithTitle: "普通宝箱", target: nil, action: nil)
    private let emote = NSButton(checkboxWithTitle: "表情宝箱", target: nil, action: nil)
    private let sound = NSButton(checkboxWithTitle: "播放轻提示音", target: nil, action: nil)
    private let screens = NSButton(checkboxWithTitle: "在所有屏幕展示", target: nil, action: nil)
    private let followup = NSButton(checkboxWithTitle: "5 分钟后再提醒一次", target: nil, action: nil)
    private let previewKind = NSPopUpButton()
    private let strength = NSPopUpButton()
    private let snooze = NSButton(title: "10 分钟后提醒", target: nil, action: nil)
    private let dismiss = NSButton(title: "本轮不再提醒", target: nil, action: nil)
    private let quiet = NSButton(title: "安静一小时", target: nil, action: nil)

    init(controller: ReminderController) {
        self.controller = controller
        super.init(frame: .zero)
        let heading = text("轻提醒，少一点打扰", size: 23, weight: .semibold)
        let intro = text("宝箱到时间时，一束流光在中央与屏幕边缘缓缓亮起。", size: 13, secondary: true)
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.textColor = .secondaryLabelColor
        let timers = row([timerCard(.normal, label: normalTime, color: .systemOrange),
                          timerCard(.emote, label: emoteTime, color: .systemPurple)])
        timers.distribution = .fillEqually
        for button in [enable, normal, emote, sound, screens, followup] {
            button.target = self; button.action = #selector(settingsChanged)
        }
        enable.font = .systemFont(ofSize: 15, weight: .semibold)
        previewKind.addItems(withTitles: ["普通宝箱", "表情宝箱", "两种一起"])
        previewKind.setAccessibilityLabel("预览宝箱类型")
        strength.addItems(withTitles: ReminderStrength.allCases.map(\.title))
        strength.setAccessibilityLabel("提醒强度")
        strength.target = self; strength.action = #selector(settingsChanged)
        let preview = NSButton(title: "预览提醒", target: self, action: #selector(previewReminder))
        preview.bezelStyle = .rounded
        preview.bezelColor = .systemTeal
        let options = column([
            enable, row([normal, emote]), separator(), followup, sound, screens,
            row([text("提醒强度", size: 13), strength]),
            text("默认在鼠标所在屏幕展示，约 4 秒后自动消失。", size: 12, secondary: true),
            row([previewKind, preview])
        ], spacing: 15)
        let settingsCard = card(options)
        snooze.target = self; snooze.action = #selector(snoozeReminder)
        dismiss.target = self; dismiss.action = #selector(dismissReminder)
        quiet.target = self; quiet.action = #selector(quietReminder)
        for button in [snooze, dismiss, quiet] { button.bezelStyle = .rounded }
        let footer = text("透明流光与光环，没有文字或宝箱图案，不占用鼠标和键盘。\n开会时可选择「安静一小时」。计时可能稍有延迟，实际开箱以游戏为准。", size: 12, secondary: true)
        let stack = column([heading, intro, status, timers, settingsCard, row([snooze, dismiss, quiet]), footer], spacing: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            timers.widthAnchor.constraint(equalTo: stack.widthAnchor),
            settingsCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func refresh() {
        let settings = controller.settings
        strength.selectItem(at: settings.effectiveStrength.rawValue)
        for (button, value) in [(enable, settings.enabled), (normal, settings.normal), (emote, settings.emote),
                                 (sound, settings.sound), (screens, settings.allScreens), (followup, settings.followup)] {
            button.state = value ? .on : .off
        }
        status.stringValue = "● " + controller.status + (settings.enabled ? controller.quietDescription : " · 提醒已关闭")
        status.textColor = controller.status == "正在监测" ? .systemTeal : .secondaryLabelColor
        normalTime.stringValue = controller.timerText(.normal)
        emoteTime.stringValue = controller.timerText(.emote)
        snooze.isEnabled = controller.hasReadyChest
        dismiss.isEnabled = controller.hasReadyChest
        quiet.title = controller.isQuiet ? "恢复提醒" : "安静一小时"
    }

    @objc private func settingsChanged() {
        controller.updateSettings(ReminderSettings(enabled: enable.state == .on, normal: normal.state == .on,
                                                   emote: emote.state == .on, sound: sound.state == .on,
                                                   allScreens: screens.state == .on, followup: followup.state == .on,
                                                   strength: ReminderStrength(rawValue: strength.indexOfSelectedItem)))
    }
    @objc private func previewReminder() {
        let kinds: [ChestKind] = previewKind.indexOfSelectedItem == 2 ? [.normal, .emote]
            : [previewKind.indexOfSelectedItem == 1 ? .emote : .normal]
        controller.preview(kinds)
    }
    @objc private func snoozeReminder() { controller.snooze() }
    @objc private func dismissReminder() { controller.dismiss() }
    @objc private func quietReminder() { controller.toggleQuiet() }

    private func timerCard(_ kind: ChestKind, label: NSTextField, color: NSColor) -> NSView {
        let name = text(kind.title, size: 13, weight: .medium)
        name.textColor = color
        label.font = .monospacedDigitSystemFont(ofSize: 31, weight: .semibold)
        return card(column([name, label], spacing: 10))
    }
    private func text(_ value: String, size: CGFloat, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: value)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        return label
    }
    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .horizontal; stack.spacing = 18
        stack.alignment = .centerY
        return stack
    }
    private func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.spacing = spacing
        stack.alignment = .leading
        return stack
    }
    private func card(_ content: NSStackView) -> NSView {
        let view = NSBox()
        view.boxType = .custom; view.titlePosition = .noTitle
        view.cornerRadius = 16; view.borderWidth = 1
        view.borderColor = .separatorColor.withAlphaComponent(0.45)
        view.fillColor = .controlBackgroundColor
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18)
        ])
        return view
    }
    private func separator() -> NSBox { let line = NSBox(); line.boxType = .separator; return line }
}
