import Foundation

// Brightness values are normalized to 0...1. Standby uses the hardware minimum.
enum BrightnessPolicy {
    static let tolerance = 0.015
    static let retryInterval: TimeInterval = 2
    static let maximumAttempts = 3

    static func target(active: Double, standby: Bool) -> Double {
        if standby { return 0 }
        return active.isFinite ? min(1, max(0.05, active)) : 0.65
    }

    // Always offer a visible, app-only response even if hardware readback
    // reports success without an observable change. Cap the shade for usability.
    static func visualDimming(active: Double) -> Double {
        let level = target(active: active, standby: false)
        return 0.65 * (1 - level) / 0.95
    }

    static func matches(_ actual: Double, target: Double) -> Bool {
        actual.isFinite && abs(actual - target) <= tolerance
    }

    static func shouldRetry(actual: Double, target: Double, attempts: Int, elapsed: TimeInterval) -> Bool {
        !matches(actual, target: target) && attempts < maximumAttempts && elapsed >= retryInterval
    }
}
