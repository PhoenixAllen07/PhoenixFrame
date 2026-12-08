# Validation report — PhoenixFrame v2.0

## Executed during portfolio packaging
- Swift 6.2.1 (Linux): `tests/run.sh` compiled MotionMath, BrightnessPolicy and PhotoLayout together with a standalone test harness and returned **PASS: 923 assertions (motion, brightness, photo geometry)**.
- `swiftc -frontend -parse` succeeded for all 11 original Swift files, including Package.swift. Syntax parsing does not resolve Apple frameworks or constitute a successful iPad application build.
- Original app source is preserved byte for byte. The added documentation and test harness do not modify app behavior.

## Manual acceptance checklist (not independently executed in this packaging environment)
- [ ] Open the Swift Playground package and build on iPadOS 17 or later.
- [ ] Import both portrait and landscape photos; relaunch and confirm local persistence.
- [ ] Rotate the device with Rotation Lock off and exercise all four scaling modes.
- [ ] Verify the clock stays inside visible image bounds for each orientation and zoom level.
- [ ] Set timeout to 15 seconds; confirm black standby, motion/tap wake, and slideshow resumption.
- [ ] Move brightness slider from 100% to 5%; verify software shade and record OS readback versus observable LCD brightness.
- [ ] Confirm standby requests zero hardware brightness and wake restores the active target.
- [ ] Stop the frame or close settings; confirm original brightness restoration.
- [ ] Enable weather, grant approximate location, verify temperature and manual refresh; test permission denial and offline behavior.
- [ ] Background and foreground the app, test camera interruptions, and monitor prolonged capture for battery/thermal behavior.

## Interpretation
The tests establish selected deterministic logic properties, not a guarantee that the physical screen backlight, camera permission flow, SwiftUI layout, or network/location behavior works on every device. Hardware brightness was reported as problematic in earlier iterations; v2.0 includes a software dimming fallback and diagnostics, but its physical effect is not yet confirmed here.
