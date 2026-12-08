# PhoenixFrame v2.0

**Motion-activated digital photo frame for iPad**  
Personal engineering project · December 2026 · Native iPadOS / SwiftUI

## Overview
PhoenixFrame repurposes an iPad into an ambient photo display inspired by the Echo Show. The front-facing camera acts as a software motion sensor: movement refreshes an inactivity timer and wakes the display from simulated standby. A configurable slideshow, floating clock, date and optional local weather turn the device into a useful always-available home display. It was developed iteratively using Swift Playground on an iPad (A16), without requiring a Mac for the on-device workflow. AI-assisted coding and on-device feedback were part of the development process.

## Features
- Front-camera, luminance-based motion sensing using AVFoundation and CoreVideo; no face recognition or camera recording.
- Default two-minute inactivity timeout; black-screen standby and minimum requested hardware brightness, with camera monitoring retained in the foreground.
- Motion or touch restores the active display; motion sensing can be disabled.
- Local photo import via PhotosPicker, persistent JPEG copies, timed crossfades and manual advance.
- Four image modes (Smart scale, Fit, Fill, Stretch); automatic viewport adaptation in portrait and landscape; no blurred background.
- Floating clock aligned to the *visible* photo rectangle, not the uncropped image. Optional bottom clock bar and clock visibility control.
- Automatic local weather with CoreLocation and Open-Meteo; no manually entered coordinates. Optional and off by default.
- Live brightness slider, OS-reported brightness readback, bounded retries, software dimming assist, and restoration of prior brightness.
- Controls hide after five seconds; tap to reveal. Preferences persist through AppStorage.

## Requirements and installation
1. An iPad running iPadOS 17 or later and a compatible version of Apple's Swift Playground. The project targets iPad, with all four iPad orientations declared.
2. Download and extract the portfolio ZIP in Files. Inside it, open the `PhoenixFrame.swiftpm` app package using Swift Playground (share/open in if necessary).
3. Run the app, open Settings, choose photos (up to 30 per picker operation), and set display preferences.
4. Tap Start frame and grant camera access when prompted. For optional weather, enable Show weather at my location and allow location while using the app. Approximate location is sufficient.
5. Keep the app foregrounded, preferably on a powered stand with the camera unobstructed. Disable Rotation Lock to test both orientations.
6. For a quick standby test, select the 15-second timeout. Walk away, wait for the black screen, then move in front of the camera or tap the display. Return the timeout to two minutes afterward.

No paid WeatherKit entitlement, API key or additional third-party Swift package is included. Internet is needed for weather and for any photos that must be retrieved from iCloud; imported photos and motion sensing work locally.

## Architecture

```mermaid
flowchart LR
  C[Front camera] --> A[MotionCamera: serial capture queue]
  A --> M[MotionMath: luminance score]
  M --> F[FrameView: state and inactivity timer]
  F --> B[BrightnessPolicy + UIKit display controls]
  P[PhotosPicker] --> S[PhotoStore: local JPEG copies]
  S --> F
  F --> L[PhotoLayout + PhotoCanvas]
  L --> D[SwiftUI display]
  F --> D
  G[CoreLocation: one-shot coordinates] --> W[Open-Meteo HTTPS API]
  W --> F
```

`PhoenixFrameApp` launches `FrameView`, which coordinates display state, camera events, photo sequencing, persisted settings, and weather. Capture runs on a dedicated serial dispatch queue; published camera changes are sent to the main queue. Photo thumbnail encoding runs in a detached utility task. UI state and location coordination are main-actor isolated. Weather requests use async/await and URLSession.

| Source file | Responsibility |
|---|---|
| `Package.swift` | iOS application manifest, version, platform, orientations, camera/location usage descriptions |
| `PhoenixFrameApp.swift` | SwiftUI application entry point |
| `FrameView.swift` | Main interface, settings, timers, lifecycle, slideshow, brightness application, weather loop |
| `MotionCamera.swift` | Camera authorization, AV capture, luminance sampling, interruption handling |
| `MotionMath.swift` | Median-compensated frame difference algorithm |
| `BrightnessPolicy.swift` | Normalized targets, software shade calculation, tolerance and retry policy |
| `PhotoStore.swift` | Photo picker import, ImageIO conversion, local storage and removal |
| `PhotoLayout.swift` | Fit/fill/smart/stretch geometry and visible intersection |
| `PhotoCanvas.swift` | High-interpolation centered image rendering and clipping |
| `WeatherLocation.swift` | Permission handling, one-shot CoreLocation request, rounded coordinates |
| `Weather.swift` | Open-Meteo HTTP request, JSON decoding, weather icon mapping |

## Technical implementation

### 1. Motion detection
The front camera is configured with an AVCaptureSession and a bi-planar YUV pixel format. At most once every 0.20 seconds (up to 5 samples/sec), the capture delegate reads the luminance plane and samples a 32 × 24 grid (768 values). Only current and previous sampled arrays are used by the comparison algorithm. The source subtracts the median signed pixel difference to reduce false detections from uniform exposure shifts.

For each sample position `i`, let `d[i] = current[i] - previous[i]`, and `m = median(d)` (upper middle value for an even-sized grid). The score is the fraction of samples where `abs(d[i] - m) > 15`. A score at or above the configured threshold publishes a motion event. Default threshold: 0.065 (6.5%); slider range: 2.5–18%. A lower threshold is more sensitive. For example, 50 of 768 changed samples gives approximately 6.51%, enough at the default threshold. This is motion estimation, not a probability of a person being present. Camera startup, rotation and brightness changes temporarily suppress motion comparisons to reduce self-triggering.

### 2. Display state and power management
- **Idle/welcome:** camera inactive, user can open settings and import photos.
- **Active frame:** disables the normal idle timer; clock/slideshow run and valid motion events reset the last-activity timestamp.
- **Standby:** after the selected inactivity period, if the enabled camera is ready, the app displays black, requests hardware brightness 0, hides controls and continues foreground capture. Slideshow advancement pauses.
- **Wake:** motion or touch clears standby and requests the saved active brightness; slideshow timing resets after standby.
- **Stop/background:** releases hardware, stops capture and restores prior brightness and idle-timer state when applicable.

The timer publishes every 0.5 seconds. This is simulated sleep, not actual device lock or power-off; iPadOS may prevent physical backlight control while the app runs through Swift Playground. Software dimming does not switch off the LCD backlight.

### 3. Brightness policy
Active brightness is clamped to 0.05–1.0 with a 0.65 fallback for nonfinite input. Standby targets 0.0. The settings slider directly calls the brightness application routine, which uses `UIScreen.main.brightness` and records the OS-reported value. Readback is considered within target if the absolute difference is no more than 0.015 (1.5 percentage points); retries are bounded to three attempts per mismatch cycle, separated by at least two seconds. The app saves and restores the original brightness when applicable.

The optional black software overlay has opacity `0.65 × (1 − activeLevel) / 0.95`. It provides a visual response independently of the hardware brightness request, capped at 65% opacity. It is applied over the app's frame and settings view, not system UI. Hardware readback is not a photometric measurement and does not prove actual backlight output. Physical behavior remains to be verified on the iPad.

### 4. Responsive photo rendering
For image dimensions `Iw × Ih` and viewport `Vw × Vh`:

- `fit = min(Vw / Iw, Vh / Ih)`
- `fill = max(Vw / Iw, Vh / Ih)`
- `smart = fit + (fill − fit) × zoom`, with zoom clamped to 0–1 (default 0.60)
- rendered width and height = original dimensions multiplied by the selected scale; Stretch instead uses the viewport dimensions independently.

The centered image is clipped to the viewport. The visible rectangle has width `min(renderedWidth, Vw)` and height `min(renderedHeight, Vh)`; its origin is half the remaining width/height. The floating clock is positioned relative to this rectangle with up to 24 points of inset, preventing the earlier off-screen clock bug caused by using the full uncropped image dimensions. Photo fit and fill trade off black borders against cropping; neither stretches the original aspect ratio.

### 5. Photo persistence
The system photo picker supplies selected image data. ImageIO applies orientation transforms and downsamples to at most 3,200 pixels on the longest dimension. A JPEG copy is encoded at quality 0.95 and stored in the application-support `FramePhotos` directory using timestamp/UUID-based filenames. The app sorts and cycles these local copies. Removing the frame's copies does not delete originals in Apple Photos.

### 6. Location and weather
Weather is opt-in. CoreLocation requests when-in-use permission and a single approximate location per refresh. Coordinates are rounded to two decimal places before sending them to Open-Meteo. A successful request obtains current `temperature_2m` in Fahrenheit and `weather_code`; the app rounds the temperature to a whole number and maps codes to SF Symbols. Successful updates repeat every 30 minutes while open; failed attempts retry after 60 seconds. There is also a manual refresh control. Weather is displayed with the clock when data is less than an hour old. The provider is Open-Meteo, **not** Apple Weather/WeatherKit; results may differ.

## Defaults and configuration
| Setting | Default / options |
|---|---|
| Inactivity timeout | 120 s; 15, 30, 60, 120, 300, 600 s |
| Slide interval | 15 s; 5–120 s in 5 s steps |
| Active brightness | 65%; 5–100% |
| Software dimming assist | On |
| Camera motion detection | On; default threshold 6.5% |
| Photo rendering | Smart scale; zoom 60% |
| Clock | On; floating overlay; optional bottom bar |
| Weather | Off; location permission only on opt-in |
| Controls | Hide after 5 s |

## Engineering iteration
The original goal was to reuse an underutilized iPad as a motion-responsive appliance. Development progressed from camera sensing and a clock to photo import, orientation-aware rendering and layout refinement. Early designs revealed excessive cropping, disliked blurred borders, intrusive header placement and an off-screen clock when a photo was cropped. The later implementation uses a configurable scale and the intersection of the rendered image with its viewport to anchor the clock. Brightness issues observed during on-device testing motivated direct slider binding, readback diagnostics, bounded hardware retries and app-level dimming assistance. Weather evolved from manual coordinate entry to automatic opt-in location retrieval.

## Validation and limitations
See `VALIDATION.md` for checks performed when preparing this package. The project is a working-development prototype, not an App Store release. Full Apple-framework compilation and the latest hardware behavior require Swift Playground or Xcode on Apple hardware. In particular, final hardware brightness and location/weather behavior have not been independently verified on the physical iPad by the packaging environment. The camera must remain available in the foreground; screen lock or backgrounding prevents reliable wake-on-motion. LCD black may still glow at minimum brightness. Dim lighting, camera movement and nonuniform illumination can cause missed or false motion triggers. Continuous camera capture consumes power and may produce heat. No person detection, face recognition, remote surveillance, or cloud photo synchronization is implemented.

## Privacy and distribution
Camera samples are processed locally; no capture recording or camera-upload code is implemented. Selected photo copies live in the app sandbox. Weather uses a third-party HTTPS service and sends rounded coordinates when enabled. This package deliberately excludes personal photographs and screenshots. No open-source license is asserted by this package. Weather attribution: [Open-Meteo](https://open-meteo.com/).

## Repository layout
- `PhoenixFrame.swiftpm/` — original v2.0 app package with all Swift source files, unchanged.
- `README.md` — setup, architecture, algorithms, design decisions and limitations.
- `docs/PhoenixFrame-Portfolio.pdf` — engineering portfolio overview.
- `docs/LINKEDIN.md` — copy-ready portfolio and post descriptions.
- `tests/main.swift` and `tests/run.sh` — standalone checks of the three platform-independent Swift logic modules.
- `VALIDATION.md` — packaging validation and on-device checklist.

## Potential future work
Full on-device brightness verification, thermal/power profiling, person-presence detection using Vision, a richer photo library manager, user-configurable schedules, and eventual App Store distribution. These are planned ideas, not current capabilities.
