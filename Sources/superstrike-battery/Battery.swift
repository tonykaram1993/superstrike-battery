/// One battery reading from the mouse.
struct Battery: Equatable, Sendable {
    enum State: Sendable { case discharging, charging, full, error }

    let percent: Int
    let state: State

    var isLow: Bool { state == .discharging && percent <= 15 }

    init(percent: Int, state: State) {
        self.percent = percent
        self.state = state
    }

    /// Reads the payload of HID++ feature 0x1004 (unified battery): percent, level flags, status.
    init?(payload: ArraySlice<UInt8>) {
        let bytes = Array(payload)
        guard bytes.count >= 3, bytes[0] <= 100 else { return nil }
        percent = Int(bytes[0])
        switch bytes[2] {
        case 0: state = .discharging
        case 1, 2: state = .charging
        case 3: state = .full
        default: state = .error
        }
    }
}
