import AppKit
import CoreGraphics

final class ProbeTransport: ProbeOutput {
    static let key = BackgroundEventFilter.key
    private let filter = BackgroundEventFilter()
    private var foregroundReceipts = KeyboardReceipts()
    private var tag: Int64 = 0
    private var mode: ProbeMode = .foreground
    private var pendingUp: CGEvent?

    private var receipts: KeyboardReceipts {
        mode == .foreground ? foregroundReceipts : filter.receipts
    }
    var receivedDown: Int { receipts.down }
    var receivedUp: Int { receipts.up }
    var healthy: Bool { tag != 0 && (mode == .foreground || filter.isHealthy) }

    func prepare(_ mode: ProbeMode) -> Bool {
        guard pendingUp == nil else { return false }
        self.mode = mode
        if mode == .background {
            tag = filter.open(resetting: true) ? filter.tag : 0
            return tag != 0
        }

        filter.close()
        foregroundReceipts = KeyboardReceipts()
        tag = 0x424F4E4700000000 | Int64(UInt32.random(in: 1...UInt32.max))
        return true
    }

    func receiveLocal(_ event: NSEvent) -> NSEvent? {
        guard let cg = event.cgEvent else { return event }
        return foregroundReceipts.consumeLocal(cg, mode: mode, tag: tag) ? nil : event
    }

    func press() -> Bool {
        guard healthy, pendingUp == nil,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: Self.key, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: Self.key, keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        }
        pendingUp = up
        down.post(tap: .cghidEventTap)
        return true
    }

    func release() { pendingUp?.post(tap: .cghidEventTap); pendingUp = nil }

    func close() {
        filter.close()
        // Keep the totals for the report, but ignore late deliveries from this run.
        tag = 0
    }
}

extension KeyboardReceipts {
    /// The local monitor swallows this run's F20 in either mode. A background
    /// event reaching the window is a leak; only the filter can acknowledge it.
    mutating func consumeLocal(_ event: CGEvent, mode: ProbeMode, tag: Int64) -> Bool {
        guard BackgroundEventFilter.matches(event, tag: tag) else { return false }
        if mode == .foreground {
            if event.type == .keyDown { down += 1 } else { up += 1 }
        }
        return true
    }
}
