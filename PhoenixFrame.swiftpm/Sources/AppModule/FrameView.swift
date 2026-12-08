import SwiftUI
import UIKit
import Combine
import PhotosUI

private enum ClockPlacement: String, CaseIterable, Identifiable {
    case overlay, bottomBar
    var id: String { rawValue }
    var title: String { self == .overlay ? "Floating clock" : "Black bottom bar" }
}

@MainActor
struct FrameView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var camera = MotionCamera()
    @StateObject private var photos = PhotoStore()
    @StateObject private var weatherLocation = WeatherLocation()

    @AppStorage("timeout") private var timeout = 120.0
    @AppStorage("slideSeconds") private var slideSeconds = 15.0
    @AppStorage("brightness") private var brightness = 0.65
    @AppStorage("visualBrightnessAssistV20") private var visualBrightnessAssist = true
    @AppStorage("sensitivity") private var sensitivity = 0.065
    @AppStorage("cameraEnabled") private var cameraEnabled = true
    // New key replaces the old adaptive/blur preference.
    @AppStorage("photoDisplayModeV13") private var photoDisplayMode: PhotoDisplayMode = .smart
    @AppStorage("smartPhotoZoom") private var smartPhotoZoom = 0.60
    @AppStorage("showClock") private var showClock = true
    @AppStorage("clockPlacementV15") private var clockPlacement: ClockPlacement = .overlay
    // New opt-in because local weather now requests device location.
    @AppStorage("weatherEnabledV19") private var weatherEnabled = false

    @State private var frameMode = false
    @State private var dimmed = false
    @State private var hardwareActive = false
    @State private var settings = false
    @State private var screen: UIScreen?
    @State private var savedBrightness: CGFloat?
    @State private var reportedBrightness: Int?
    @State private var lastStandbyBrightness: Int?
    @State private var lastRequestedBrightness: Double?
    @State private var brightnessAttempts = 0
    @State private var lastBrightnessAttempt = Date.distantPast
    @State private var savedIdleTimer = false
    @State private var now = Date()
    @State private var lastActivity = Date()
    @State private var lastSlide = Date()
    @State private var currentPhoto: UIImage?
    @State private var index = 0
    @State private var weather: FrameWeather?
    @State private var weatherMessage = "Weather disabled"
    @State private var weatherRefresh = 0
    @State private var selections = [PhotosPickerItem]()
    @State private var confirmClear = false
    @State private var controlsUntil = Date.distantPast

    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geometry in
            // Use the actual app viewport, not a fixed device resolution.
            // This also adapts to iPad window resizing and multitasking.
            let landscape = geometry.size.width > geometry.size.height
            let hasPhoto = frameMode && currentPhoto != nil
            let separateBar = hasPhoto && showClock && clockPlacement == .bottomBar
            let barHeight = separateBar ? min(landscape ? 82.0 : 96.0, geometry.size.height * 0.22) : 0
            let photoViewport = CGSize(width: geometry.size.width,
                                       height: max(1, geometry.size.height - barHeight))
            ZStack {
                Color.black
                if !dimmed {
                    if hasPhoto {
                        VStack(spacing: 0) {
                            backdrop(size: photoViewport)
                            if separateBar {
                                bottomClockBar(height: barHeight, landscape: landscape)
                            }
                        }
                    } else {
                        backdrop(size: geometry.size)
                        clock(size: geometry.size, full: true, landscape: landscape)
                    }
                    if frameMode {
                        // The tap target is behind the actual buttons, not on top of them.
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { toggleControls() }
                            .accessibilityLabel("Show or hide frame controls")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { toggleControls() }
                        if hasPhoto && showClock && !separateBar {
                            floatingClock(viewport: photoViewport)
                        }
                        if controlsVisible || (cameraEnabled && !camera.ready) {
                            frameControls(landscape: landscape)
                                .transition(.opacity)
                        }
                    } else {
                        welcomeControls(landscape: landscape)
                    }
                }
                if dimmed {
                    Color.black.contentShape(Rectangle()).onTapGesture {
                        wake()
                        revealControls()
                    }
                    .accessibilityLabel("Wake photo frame")
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .onChange(of: landscape) { _, _ in
                // Treat a viewport orientation change as activity without restarting the slideshow.
                if frameMode && hardwareActive {
                    wake()
                    camera.suppressMotion(for: 1.0)
                }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if frameMode && !dimmed && visualBrightnessAssist {
                brightnessShade
            }
        }
        .preferredColorScheme(.dark)
        .persistentSystemOverlays(frameMode ? .hidden : .automatic)
        .statusBar(hidden: frameMode)
        .sheet(isPresented: $settings) { settingsView }
        .onAppear { loadPhoto(at: 0) }
        .onDisappear {
            releaseHardware()
            restoreBrightness()
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active {
                if frameMode { activateHardware() }
                refreshBrightness(force: true)
            } else if newPhase == .background {
                releaseHardware()
                restoreBrightness()
            } else if hardwareActive {
                releaseHardware()
            }
        }
        .onChange(of: settings) { _, isOpen in
            if isOpen { refreshBrightness(force: true) }
            else if !hardwareActive { restoreBrightness() }
        }
        .onChange(of: camera.ready) { _, ready in
            guard frameMode, hardwareActive else { return }
            if !ready || !dimmed { wake() }
        }
        .onReceive(camera.$lastMotion.dropFirst()) { timestamp in
            guard frameMode, hardwareActive, cameraEnabled, camera.ready else { return }
            lastActivity = timestamp
            if dimmed { wake() }
        }
        .onReceive(timer) { tick($0) }
        .onChange(of: photos.files) { _, _ in loadPhoto(at: 0) }
        .onChange(of: selections) { _, items in
            guard !items.isEmpty else { return }
            Task { await photos.add(items); selections = [] }
        }
        .task(id: weatherKey) { await updateWeatherLoop() }
    }

    @ViewBuilder private func backdrop(size: CGSize) -> some View {
        if let photo = currentPhoto, frameMode {
            ZStack {
                Color.black
                PhotoCanvas(photo: photo, viewport: size,
                            mode: photoDisplayMode, zoom: smartPhotoZoom)
                    .id(index)
                    .transition(.opacity)

            }
            .frame(width: size.width, height: size.height)
            .clipped()
        } else {
            LinearGradient(colors: [Color(red: 0.06, green: 0.10, blue: 0.17), .black, Color(red: 0.13, green: 0.07, blue: 0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var controlsVisible: Bool { now < controlsUntil }

    private func revealControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            controlsUntil = Date().addingTimeInterval(5)
        }
    }

    private func toggleControls() {
        wake()
        if controlsVisible {
            withAnimation(.easeInOut(duration: 0.2)) { controlsUntil = .distantPast }
        } else {
            revealControls()
        }
    }

    private func clockDetails() -> some View {
        HStack(spacing: 9) {
            Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if weatherEnabled, let weather, now.timeIntervalSince(weather.updated) < 3600 {
                Image(systemName: weather.icon)
                Text("\(weather.temperature)°F")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.white.opacity(0.87))
    }

    private func floatingClock(viewport: CGSize) -> some View {
        let visible = currentPhoto.map {
            PhotoLayout.visibleRect($0.size, in: viewport, mode: photoDisplayMode, zoom: smartPhotoZoom)
        } ?? CGRect(origin: .zero, size: viewport)
        let shortSide = min(visible.width, visible.height)
        let inset = min(24, shortSide * 0.08)
        let innerPadding = min(16, shortSide * 0.06)
        let timeSize = min(52, max(12, shortSide * 0.075), visible.width * 0.20)
        return ZStack(alignment: .bottomLeading) {
            Color.clear
            VStack(alignment: .leading, spacing: 3) {
                Text(now.formatted(.dateTime.hour().minute()))
                    .font(.system(size: timeSize, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                clockDetails()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, innerPadding)
            .padding(.vertical, min(10, shortSide * 0.04))
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 4)
            .frame(maxWidth: max(0, visible.width - 2 * inset), alignment: .leading)
            .padding(inset)
        }
        .frame(width: visible.width, height: visible.height, alignment: .bottomLeading)
        .clipped()
        .frame(width: viewport.width, height: viewport.height, alignment: .center)
        .allowsHitTesting(false)
    }

    private func bottomClockBar(height: CGFloat, landscape: Bool) -> some View {
        HStack(spacing: landscape ? 22 : 12) {
            Text(now.formatted(.dateTime.hour().minute()))
                .font(.system(size: min(39, height * 0.52), weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            clockDetails()
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color.black)
        .allowsHitTesting(false)
    }

    private func clock(size: CGSize, full: Bool, landscape: Bool) -> some View {
        let centered = full || !landscape
        let shortSide = min(size.width, size.height)
        let clockSize = full
            ? min(size.width * 0.17, shortSide * 0.23, 145)
            : min(size.width * (landscape ? 0.085 : 0.13), shortSide * 0.15, 88)
        return VStack(alignment: centered ? .center : .leading, spacing: 4) {
            if full {
                Text("P H O E N I X F R A M E")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                    .padding(.bottom, 12)
            }
            Text(now.formatted(.dateTime.hour().minute()))
                .font(.system(size: clockSize, weight: .thin, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(full ? .title2 : .title3).foregroundStyle(.white.opacity(0.9))
            if weatherEnabled, let weather, now.timeIntervalSince(weather.updated) < 3600 {
                HStack(spacing: 8) {
                    Image(systemName: weather.icon)
                    Text("\(weather.temperature)°F")
                    Text("· Open-Meteo").font(.caption2).opacity(0.75)
                }.font(.headline).padding(.top, 6)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 10)
        .multilineTextAlignment(centered ? .center : .leading)
        .padding(.horizontal, full ? 20 : (landscape ? 40 : 24))
        .padding(.bottom, full ? 20 : (landscape ? 40 : 48))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: full ? .center : (landscape ? .bottomLeading : .bottom))
        .offset(y: full && !frameMode ? -45 : 0)
        .allowsHitTesting(false)
    }

    private func welcomeControls(landscape: Bool) -> some View {
        VStack {
            HStack {
                Spacer()
                Button { settings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(.bordered)
            }.padding(landscape ? 30 : 22)
            Spacer()
            VStack(spacing: 13) {
                Text(photos.files.isEmpty ? "Add photos or start with the clock." : "\(photos.files.count) photos ready for your frame")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button { startFrame() } label: {
                    Label("Start frame", systemImage: "play.fill")
                        .font(.headline).padding(.horizontal, 28).padding(.vertical, 10)
                }.buttonStyle(.borderedProminent).tint(.orange).disabled(photos.busy)
                Button { settings = true } label: { Text("Choose photos & customize") }
                    .font(.subheadline).tint(.white)
                Text("Tap the frame to reveal controls. Keep your iPad plugged in.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.bottom, landscape ? 44 : 58)
        }.padding(.horizontal, 15)
    }

    private func frameControls(landscape: Bool) -> some View {
        VStack {
            HStack(spacing: landscape ? 10 : 6) {
                HStack(spacing: 6) {
                    Circle().fill(cameraEnabled ? (camera.ready ? Color.green : Color.orange) : Color.gray).frame(width: 7, height: 7)
                    Text(cameraEnabled ? camera.status : "Motion detection off")
                        .font(.caption).lineLimit(2)
                    if cameraEnabled && camera.ready {
                        Text("· \(Int(camera.motion * 100))%")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }.padding(10).background(.black.opacity(0.6), in: Capsule())
                Spacer()
                if photos.files.count > 1 {
                    Button { nextPhoto(); wake(); revealControls() } label: { Image(systemName: "forward.end.fill") }
                        .accessibilityLabel("Next photo")
                }
                Button { stopFrame(); settings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
                Button { stopFrame() } label: { Image(systemName: "stop.fill") }
                    .accessibilityLabel("Stop frame")
            }
            .buttonStyle(.bordered).tint(.white)
            .padding(.horizontal, landscape ? 28 : 18)
            .padding(.top, 42)
            if cameraEnabled && !camera.ready {
                Text("Auto-dimming waits until the camera is ready.")
                    .font(.caption).padding(8).background(.black.opacity(0.7), in: Capsule())
            }
            Spacer(minLength: 0)
        }
    }

    private var settingsView: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $selections, maxSelectionCount: 30, matching: .images) {
                        Label("Add photos", systemImage: "photo.on.rectangle.angled")
                    }.disabled(photos.busy)
                    if photos.busy { ProgressView("Importing photos…") }
                    LabeledContent("Saved photos", value: "\(photos.files.count)")
                    if !photos.message.isEmpty { Text(photos.message).font(.caption).foregroundStyle(.secondary) }
                    Button("Remove all frame photos", role: .destructive) { confirmClear = true }
                        .disabled(photos.files.isEmpty || photos.busy)
                    Picker("Photo display", selection: $photoDisplayMode) {
                        ForEach(PhotoDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    if photoDisplayMode == .smart {
                        VStack(alignment: .leading) {
                            Text("Photo zoom: \(Int(smartPhotoZoom * 100))%")
                            Slider(value: $smartPhotoZoom, in: 0...1, step: 0.05)
                            HStack { Text("Entire photo"); Spacer(); Text("Full screen") }
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Stepper("Photo interval: \(Int(slideSeconds)) sec", value: $slideSeconds, in: 5...120, step: 5)
                    Toggle("Show clock and date", isOn: $showClock)
                    if showClock {
                        Picker("Clock layout", selection: $clockPlacement) {
                            ForEach(ClockPlacement.allCases) { placement in
                                Text(placement.title).tag(placement)
                            }
                        }
                    }
                } header: { Text("Photo library") } footer: {
                    Text("The floating clock now anchors inside the visible, cropped photo area in the lower-left corner with spacing from the photo edges, instead of floating against the full screen. Choose Black bottom bar if you prefer the clock outside the photo. Tap the frame to show controls; they hide after 5 seconds. Smart scale balances zoom and cropping with an adjustable slider. Unused space is solid black. Fit shows the whole photo; Fill covers the screen by cropping; Stretch covers it by changing proportions. No mode uses blurred backgrounds. New imports retain up to 3200 pixels on the longest side. Removing copies does not delete your originals.")
                }
                Section {
                    Toggle("Use front camera", isOn: $cameraEnabled)
                    Picker("Dim after inactivity", selection: $timeout) {
                        Text("15 seconds (test)").tag(15.0)
                        Text("30 seconds").tag(30.0)
                        Text("1 minute").tag(60.0)
                        Text("2 minutes").tag(120.0)
                        Text("5 minutes").tag(300.0)
                        Text("10 minutes").tag(600.0)
                    }
                    VStack(alignment: .leading) {
                        Text("Motion sensitivity")
                        Slider(value: $sensitivity, in: 0.025...0.18, step: 0.005)
                        HStack { Text("More sensitive"); Spacer(); Text("Less sensitive") }.font(.caption).foregroundStyle(.secondary)
                    }.disabled(!cameraEnabled)
                    VStack(alignment: .leading) {
                        Text("Active brightness: \(Int(brightness * 100))%")
                        Slider(value: brightnessBinding, in: 0.05...1.0, step: 0.05)
                        Toggle("App dimming assist", isOn: $visualBrightnessAssist)
                        Text("Makes the frame and this settings sheet visibly dimmer even if iPadOS ignores hardware brightness requests. Turn off for hardware-only control.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let reportedBrightness {
                            LabeledContent("iPad-reported brightness", value: "\(reportedBrightness)%")
                                .font(.caption)
                            if abs(Double(reportedBrightness) - brightness * 100) > 3 {
                                Text("The iPad is not reporting the requested hardware brightness. App dimming assist can still darken the content, but cannot lower the LCD backlight. Use Control Center to set the backlight if needed.")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        } else {
                            Text("Waiting for display brightness…").font(.caption).foregroundStyle(.secondary)
                        }
                        if let lastStandbyBrightness {
                            LabeledContent("Last standby readback", value: "\(lastStandbyBrightness)%")
                                .font(.caption)
                        }
                        Text("Drag the slider to preview immediately. At 100%, app dimming assist is transparent. The percentage requests hardware brightness; assist additionally darkens the content.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Motion & display") } footer: {
                    Text("Standby requests minimum hardware brightness (0%) and displays black while the camera keeps running. Motion or a tap restores your selected brightness. If the iPad ignores the hardware request, the LCD backlight and system indicators can stay visible; software dimming cannot switch them off. Your previous brightness is restored when the frame stops or settings close. With the camera off, automatic dimming is disabled.")
                }
                Section {
                    Toggle("Show weather at my location", isOn: $weatherEnabled)
                    if weatherEnabled {
                        Label("My location", systemImage: "location.fill")
                        if let weather, now.timeIntervalSince(weather.updated) < 3600 {
                            LabeledContent("Current weather") {
                                Label("\(weather.temperature)°F", systemImage: weather.icon)
                            }
                        }
                        Text(weatherMessage).font(.caption).foregroundStyle(.secondary)
                        Button { weatherRefresh += 1 } label: {
                            Label("Refresh weather", systemImage: "arrow.clockwise")
                        }
                        if weatherLocation.result == .blocked {
                            Button("Open location settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                        Link("Weather data: Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                            .font(.caption)
                    }
                } header: { Text("Weather") } footer: {
                    Text("Uses iPad Location Services to find local weather automatically. Approximate location is sufficient. Rounded coordinates are sent to Open-Meteo to retrieve weather every 30 minutes while the app is open. No Apple Weather account is needed. Camera images and photos are never sent. Weather appears alongside the clock.")
                }
                Section("About") {
                    LabeledContent("Version", value: "2.0")
                    LabeledContent("Screen orientation", value: "Automatic")
                    Text("Camera frames are processed locally in memory, never recorded or stored. General motion detection, not face recognition.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("PhoenixFrame settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false }.disabled(photos.busy) } }
            .confirmationDialog("Remove all local frame copies?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Remove copies", role: .destructive) { photos.clear() }
            } message: { Text("Your original Apple Photos will not be deleted.") }
        }
        .overlay {
            if visualBrightnessAssist { brightnessShade }
        }
        .onAppear { refreshBrightness(force: true, preview: true) }
        .onDisappear {
            if !hardwareActive { restoreBrightness() }
        }
        .interactiveDismissDisabled(photos.busy)
    }

    private var brightnessShade: some View {
        Color.black.opacity(BrightnessPolicy.visualDimming(active: brightness))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // Apply on each slider event, directly from the settings sheet. Do not rely
    // on an AppStorage change propagating to the presenting view first.
    private var brightnessBinding: Binding<Double> {
        Binding(get: { brightness }, set: { newValue in
            brightness = newValue
            refreshBrightness(force: true, preview: true, activeValue: newValue)
        })
    }

    private func startFrame() {
        frameMode = true
        revealControls()
        lastActivity = Date()
        lastSlide = Date()
        if phase == .active { activateHardware() }
    }

    private func stopFrame() {
        frameMode = false
        controlsUntil = .distantPast
        releaseHardware()
    }

    private func activateHardware() {
        guard !hardwareActive else { return }
        hardwareActive = true
        savedIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        if cameraEnabled { camera.start(sensitivity: sensitivity) }
        wake()
    }

    private func releaseHardware() {
        guard hardwareActive else { return }
        hardwareActive = false
        camera.stop()
        restoreBrightness()
        UIApplication.shared.isIdleTimerDisabled = savedIdleTimer
        dimmed = false
    }

    // UIKit documents brightness as supported only on the main screen.
    // This is an iPad-only app; use that screen for hardware brightness.
    private func refreshBrightness(force: Bool = false, preview: Bool = false,
                                   activeValue: Double? = nil) {
        guard phase != .background, hardwareActive || settings || preview else { return }
        let display = UIScreen.main
        if screen !== display {
            restoreBrightness()
            screen = display
            savedBrightness = display.brightness
        }
        let target = BrightnessPolicy.target(active: activeValue ?? brightness,
                                             standby: hardwareActive && dimmed && !preview)
        let changed = lastRequestedBrightness != target
        if changed || force {
            lastRequestedBrightness = target
            brightnessAttempts = 0
            lastBrightnessAttempt = .distantPast
        }
        let actual = Double(display.brightness)
        if force {
            // Write even if the cached/readback value already matches.
            brightnessAttempts = 1
            lastBrightnessAttempt = Date()
            if hardwareActive { camera.suppressMotion(for: 1.2) }
            display.brightness = CGFloat(target)
        } else if BrightnessPolicy.matches(actual, target: target) {
            // A later system adjustment gets its own bounded retry window.
            brightnessAttempts = 0
            lastBrightnessAttempt = .distantPast
        } else if BrightnessPolicy.shouldRetry(actual: actual, target: target,
                    attempts: brightnessAttempts, elapsed: Date().timeIntervalSince(lastBrightnessAttempt)) {
            brightnessAttempts += 1
            lastBrightnessAttempt = Date()
            // A backlight change can temporarily look like camera motion.
            if hardwareActive { camera.suppressMotion(for: 1.2) }
            display.brightness = CGFloat(target)
        }
        // Read back the OS-reported level; do not claim the hardware accepted it.
        let readback = Double(display.brightness)
        let percent = readback.isFinite ? Int((min(1, max(0, readback)) * 100).rounded()) : nil
        if reportedBrightness != percent { reportedBrightness = percent }
        if hardwareActive && dimmed && lastStandbyBrightness != percent {
            lastStandbyBrightness = percent
        }
    }

    private func restoreBrightness() {
        if let screen, let savedBrightness { screen.brightness = savedBrightness }
        screen = nil
        savedBrightness = nil
        reportedBrightness = nil
        lastRequestedBrightness = nil
        brightnessAttempts = 0
        lastBrightnessAttempt = .distantPast
    }

    private func wake() {
        lastActivity = Date()
        if dimmed { lastSlide = Date(); camera.suppressMotion(for: 1.0) }
        dimmed = false
        refreshBrightness(force: true)
    }

    private func sleep() {
        guard !dimmed else { return }
        // Ignore the momentary change in illumination caused by dimming the screen.
        camera.suppressMotion(for: 1.2)
        dimmed = true
        controlsUntil = .distantPast
        refreshBrightness(force: true)
    }

    private func tick(_ time: Date) {
        if controlsUntil != .distantPast && time >= controlsUntil {
            withAnimation(.easeInOut(duration: 0.2)) { controlsUntil = .distantPast }
        }
        now = time
        // Continue checking the brightness even while the frame is in standby.
        refreshBrightness()
        guard frameMode, hardwareActive, !dimmed else { return }
        if cameraEnabled && camera.ready && time.timeIntervalSince(lastActivity) >= timeout {
            sleep(); return
        }
        if time.timeIntervalSince(lastSlide) >= slideSeconds { nextPhoto() }
    }

    private func loadPhoto(at target: Int) {
        guard !photos.files.isEmpty else { currentPhoto = nil; index = 0; return }
        let safe = min(max(target, 0), photos.files.count - 1)
        let image = UIImage(contentsOfFile: photos.files[safe].path)
        withAnimation(.easeInOut(duration: 0.8)) {
            index = safe; currentPhoto = image
        }
        lastSlide = Date()
    }

    private func nextPhoto() {
        lastSlide = Date()
        guard photos.files.count > 1 else { return }
        loadPhoto(at: (index + 1) % photos.files.count)
    }

    // An inactive phase can be the location permission prompt itself. Do not
    // cancel the request just because that system prompt appears.
    private var weatherKey: String {
        "\(weatherEnabled)|\(phase == .background)|\(weatherRefresh)"
    }

    private func updateWeatherLoop() async {
        guard !Task.isCancelled else { return }
        weatherLocation.cancel()
        guard weatherEnabled else {
            weather = nil
            weatherMessage = "Weather disabled"
            return
        }
        guard phase != .background else { return }

        while !Task.isCancelled {
            weatherMessage = "Finding your location…"
            weatherLocation.begin()
            let started = Date()
            var coordinates: WeatherLocation.Coordinates?
            var retry = 60

            locationLoop: while !Task.isCancelled {
                switch weatherLocation.result {
                case .located(let value):
                    coordinates = value
                    break locationLoop
                case .blocked:
                    weather = nil
                    weatherMessage = "Location access is off. Allow location while using the app in iPad Settings."
                    break locationLoop
                case .failed:
                    weatherMessage = "Could not find your location. Check Location Services and Wi-Fi, then refresh."
                    break locationLoop
                case .permission:
                    weatherMessage = "Allow location while using the app. Approximate location is fine."
                case .idle, .locating:
                    weatherMessage = "Finding your location…"
                }
                if Date().timeIntervalSince(started) > 60 {
                    weatherMessage = "Location is taking too long. Check location permissions and tap Refresh weather."
                    break locationLoop
                }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            if let coordinates {
                weatherMessage = "Updating local weather…"
                do {
                    let result = try await FrameWeather.fetch(latitude: coordinates.latitude,
                                                              longitude: coordinates.longitude)
                    guard !Task.isCancelled else { return }
                    weather = result
                    weatherMessage = "My location · Updated \(result.updated.formatted(date: .omitted, time: .shortened))"
                    retry = 1800
                } catch {
                    guard !Task.isCancelled else { return }
                    weatherMessage = "Weather unavailable. Check your internet connection."
                }
            } else if weatherLocation.result != .blocked {
                weatherLocation.cancel()
            }
            do { try await Task.sleep(for: .seconds(retry)) } catch { return }
        }
    }
}
