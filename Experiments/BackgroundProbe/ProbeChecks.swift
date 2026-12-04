import CoreGraphics
import Foundation

private final class CheckOutput: ProbeOutput {
    var receivedDown = 0
    var receivedUp = 0
    var healthy = true
    var acknowledgeDown = true
    var acknowledgeUp = true
    var held = false
    var downs = 0
    var ups = 0
    func prepare(_ mode: ProbeMode) -> Bool { receivedDown = 0; receivedUp = 0; return healthy }
    func press() -> Bool {
        precondition(!held); held = true; downs += 1
        if acknowledgeDown { receivedDown += 1 }
        return true
    }
    func release() {
        precondition(held); held = false; ups += 1
        if acknowledgeUp { receivedUp += 1 }
    }
    func close() {}
}

enum ProbeChecks {
    static func run() {
        for scenario in ["complete", "no-ack", "missing-down", "missing-up", "filter-failed", "focus-lost", "stop-held"] {
            var time: TimeInterval = 0
            let output = CheckOutput()
            let session = ProbeSession(output: output, now: { time }, interval: { 0.1 })
            precondition(session.start(.background))
            time = 7.9; session.tick(); precondition(output.downs == 0)
            output.acknowledgeDown = scenario != "no-ack" && scenario != "missing-down"
            output.acknowledgeUp = scenario != "no-ack" && scenario != "missing-up"
            time = 8; session.tick(); precondition(output.downs == 1)
            if scenario == "filter-failed" { output.healthy = false }
            if scenario == "focus-lost" { session.gate = { _ in "focus" } }
            if scenario == "stop-held" { session.stop() }
            for _ in 0..<2500 { time += 0.01; session.tick() }
            precondition(!session.busy && !output.held && output.downs == output.ups)
            precondition(output.downs == (scenario == "complete" ? 100 : 1))
            precondition(session.passed == (scenario == "complete"))
        }
        checkLocalReceipts()
        print("PASS: 100 pairs, missing or partial ack, filter failure, focus loss, held-key stop, foreground F20, run tags, uncredited background leaks; no events posted.")
    }

    private static func checkLocalReceipts() {
        var local = KeyboardReceipts()
        precondition(ProbeTransport.key == 0x5A, "The Lab must send F20")
        let down = CGEvent(keyboardEventSource: nil, virtualKey: ProbeTransport.key, keyDown: true)!
        let up = CGEvent(keyboardEventSource: nil, virtualKey: ProbeTransport.key, keyDown: false)!
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: 42)
            precondition(!local.consumeLocal(event, mode: .foreground, tag: 43))
            precondition(!local.consumeLocal(event, mode: .background, tag: 43))
            precondition(local.consumeLocal(event, mode: .background, tag: 42))
        }
        precondition(local == KeyboardReceipts())
        precondition(local.consumeLocal(down, mode: .foreground, tag: 42))
        precondition(local == KeyboardReceipts(down: 1, up: 0))
        precondition(local.consumeLocal(up, mode: .foreground, tag: 42))

        down.setIntegerValueField(.keyboardEventKeycode, value: 0)
        precondition(!local.consumeLocal(down, mode: .foreground, tag: 42))
        up.setIntegerValueField(.eventSourceUserData, value: 0)
        precondition(!local.consumeLocal(up, mode: .foreground, tag: 0))
        precondition(local == KeyboardReceipts(down: 1, up: 1))
    }
}
