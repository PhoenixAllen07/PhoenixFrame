// A small luminance-only comparison that ignores uniform exposure shifts.
enum MotionMath {
    static func score(current: [UInt8], previous: [UInt8]) -> Double {
        guard !current.isEmpty, current.count == previous.count else { return 0 }
        let shifts = zip(current, previous).map { Int($0.0) - Int($0.1) }
        let median = shifts.sorted()[shifts.count / 2]
        let changed = shifts.reduce(0) { $0 + (abs($1 - median) > 15 ? 1 : 0) }
        return Double(changed) / Double(current.count)
    }
}
