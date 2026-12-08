# LinkedIn project entry

**Project name:** PhoenixFrame | Motion-Activated Digital Photo Frame for iPad

**Dates:** December 2026 – Present (change end date if you consider it complete)

**Description:**

Designed and developed PhoenixFrame, a native iPadOS application that repurposes an existing iPad into a motion-activated digital photo frame inspired by the Amazon Echo Show. Built using Swift and SwiftUI directly on an iPad (A16) through Swift Playground, with AI-assisted development and iterative on-device testing.

Implemented front-camera motion detection using AVFoundation and CoreVideo, sampling 768 luminance values per comparison at up to five samples per second. Developed a median-compensated frame-difference algorithm to reduce sensitivity to global exposure changes, configurable motion thresholds, and an inactivity-driven standby/wake state machine.

Engineered responsive photo rendering for portrait and landscape orientations, including configurable fit/fill interpolation, local photo persistence through PhotosUI and ImageIO, timed crossfades, and a clock anchored to the visible image bounds. Integrated UIKit brightness requests, readback diagnostics, retry logic, and a software dimming fallback. Added opt-in location-based weather using CoreLocation, async/await, URLSession, and the Open-Meteo REST API.

The project emphasizes privacy-conscious local camera processing, modular architecture, resource management, and iterative user-interface refinement. Hardware brightness behavior remains under validation because iPadOS limits camera operation during true sleep and may restrict backlight control.

**Skills:** Swift, SwiftUI, iPadOS Development, AVFoundation, Computer Vision, CoreVideo, UIKit, CoreLocation, REST APIs, JSON, Software Engineering, UI/UX Design, Automation, Algorithm Development, Testing and Debugging.

---

# LinkedIn feed post

I recently developed PhoenixFrame, a native iPadOS application that turns an underutilized iPad into a motion-activated digital photo frame, inspired by the Amazon Echo Show.

The idea was to create a display that automatically wakes when someone walks by, presents a personalized photo slideshow with the time, date and optional local weather, and dims after a configurable period of inactivity.

I built the project directly on my iPad (A16) using Swift Playground, without a Mac, combining AI-assisted development with iterative on-device testing and debugging.

Some of the technical highlights include:
• Front-camera motion detection using AVFoundation and CoreVideo, with a 32 × 24 luminance sampling grid and median-compensated frame differencing.
• An event-driven wake/standby system with configurable motion thresholds and inactivity timers.
• Responsive photo scaling and visible-image geometry for portrait and landscape layouts.
• Photo import and persistent local storage through PhotosUI and ImageIO.
• UIKit brightness management with readback diagnostics, retries and software dimming assistance.
• Automatic location-based weather using CoreLocation and the Open-Meteo REST API.

The most interesting part was iterating through real usability and hardware constraints: camera access in the foreground, photo cropping, clock positioning, and display brightness behavior. The project is still being refined, particularly the hardware-level brightness behavior in Swift Playground.

PhoenixFrame was a great opportunity to combine software engineering, computer vision, hardware integration, automation and user-interface design into a practical application.

#Swift #SwiftUI #iPadOS #SoftwareEngineering #ComputerVision #Automation #EngineeringProjects
