import Foundation
var count = 0
func check(_ ok: @autoclosure () -> Bool, _ label: String) {
    guard ok() else { fatalError("FAIL: \(label)") }
    count += 1
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a-b) < 0.00001 }
let previous = [UInt8](repeating: 100, count: 768)
check(MotionMath.score(current: [], previous: []) == 0, "empty")
check(MotionMath.score(current: [1], previous: [1,2]) == 0, "mismatch")
check(MotionMath.score(current: previous, previous: previous) == 0, "identical")
check(MotionMath.score(current: Array(repeating: 130, count: 768), previous: previous) == 0, "uniform exposure")
var moved = previous
for i in 0..<50 { moved[i] = 140 }
check(near(MotionMath.score(current: moved, previous: previous), 50.0/768), "localized motion")
check(MotionMath.score(current: moved, previous: previous) >= 0.065, "default detection")
var small = previous
small[0] = 115
check(MotionMath.score(current: small, previous: previous) == 0, "strict pixel threshold")
for active in [0.0, 0.05, 0.25, 0.65, 1.0, 1.2] {
    check(near(BrightnessPolicy.target(active: active, standby: false), min(1,max(0.05,active))), "active clamp")
    check(BrightnessPolicy.target(active: active, standby: true) == 0, "standby")
    check((0...0.65).contains(BrightnessPolicy.visualDimming(active: active)), "shade bounded")
}
check(near(BrightnessPolicy.target(active: .nan, standby: false), 0.65), "NaN fallback")
check(near(BrightnessPolicy.visualDimming(active: 0.05), 0.65), "max shade")
check(BrightnessPolicy.visualDimming(active: 1) == 0, "no shade at full")
check(BrightnessPolicy.matches(0.65, target: 0.64), "match")
check(!BrightnessPolicy.matches(0.65, target: 0.60), "mismatch")
check(BrightnessPolicy.shouldRetry(actual: 0.7, target: 0, attempts: 1, elapsed: 2), "retry")
check(!BrightnessPolicy.shouldRetry(actual: 0.7, target: 0, attempts: 3, elapsed: 2), "retry cap")
check(!BrightnessPolicy.shouldRetry(actual: 0.7, target: 0, attempts: 1, elapsed: 1), "retry interval")
check(!BrightnessPolicy.shouldRetry(actual: 0, target: 0, attempts: 1, elapsed: 2), "matching no retry")
for image in [CGSize(width: 3000,height: 4000), CGSize(width: 4000,height: 3000), CGSize(width: 1000,height: 1000), CGSize(width: 4000,height: 500)] {
    for viewport in [CGSize(width: 2360,height: 1640), CGSize(width: 1640,height: 2360), CGSize(width: 500,height: 400)] {
        for mode in PhotoDisplayMode.allCases {
            for zoom in [0.0, 0.25, 0.6, 1.0] {
                let s = PhotoLayout.scaled(image, in: viewport, mode: mode, zoom: zoom)
                let r = PhotoLayout.visibleRect(image, in: viewport, mode: mode, zoom: zoom)
                check(r.minX >= 0 && r.minY >= 0 && r.maxX <= viewport.width + 0.00001 && r.maxY <= viewport.height + 0.00001, "visible rect within viewport")
                check(near(r.midX, viewport.width/2) && near(r.midY, viewport.height/2), "visible rect centered")
                check(near(r.width,min(s.width,viewport.width)) && near(r.height,min(s.height,viewport.height)), "intersection dimensions")
                if mode != .stretch { check(near(s.width/s.height,image.width/image.height), "aspect ratio preserved") }
                else { check(s == viewport, "stretch dimensions") }
                if mode == .fit || (mode == .smart && zoom == 0) { check(s.width <= viewport.width + 0.00001 && s.height <= viewport.height + 0.00001, "fit") }
                if mode == .fill || (mode == .smart && zoom == 1) { check(s.width >= viewport.width - 0.00001 && s.height >= viewport.height - 0.00001, "fill") }
            }
        }
    }
}
check(PhotoLayout.scaled(.zero, in: CGSize(width: 100,height: 100), mode: .smart) == .zero, "invalid input")
print("PASS: \(count) assertions (motion, brightness, photo geometry)")
