import AppKit

/// A single app window with independent manual-run and reminder pages.
final class MainContentView: NSView {
    private let tabs = NSSegmentedControl(labels: ["敲击", "自动助手"], trackingMode: .selectOne,
                                          target: nil, action: nil)
    private var pages: [NSScrollView] = []

    init(manual: NSView, assistant: NSView) {
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)!)
        icon.contentTintColor = .systemTeal
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let title = NSTextField(labelWithString: "Bongo Tap")
        title.font = .systemFont(ofSize: 24, weight: .bold)
        let version = NSTextField(labelWithString: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版")
        version.font = .systemFont(ofSize: 12); version.textColor = .secondaryLabelColor
        let heading = NSStackView(views: [icon, title, version])
        heading.spacing = 10; heading.alignment = .centerY
        tabs.selectedSegment = 0
        tabs.target = self; tabs.action = #selector(selectPage)
        tabs.segmentStyle = .rounded
        tabs.setWidth(120, forSegment: 0); tabs.setWidth(120, forSegment: 1)
        let header = NSStackView(views: [heading, tabs])
        header.orientation = .vertical; header.alignment = .leading; header.spacing = 20
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)
        let line = NSBox(); line.boxType = .separator; line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            line.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        for (index, page) in [manual, assistant].enumerated() {
            let scroll = NSScrollView()
            scroll.contentView = TopAlignedClipView()
            scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
            scroll.documentView = page
            scroll.translatesAutoresizingMaskIntoConstraints = false
            page.translatesAutoresizingMaskIntoConstraints = false
            addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 1),
                scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
                page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
                page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
                page.heightAnchor.constraint(equalToConstant: index == 0 ? 720 : 680)
            ])
            pages.append(scroll)
        }
        selectPage()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    @objc private func selectPage() {
        for (index, page) in pages.enumerated() { page.isHidden = index != tabs.selectedSegment }
    }
}

private final class TopAlignedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
