// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "PhoenixFrame",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "PhoenixFrame",
            targets: ["AppModule"],
            bundleIdentifier: "com.phoenixframe.ipad",
            displayVersion: "2.0",
            bundleVersion: "10",
            appIcon: .placeholder(icon: .camera),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .landscapeRight, .landscapeLeft, .portraitUpsideDown(.when(deviceFamilies: [.pad]))],
            capabilities: [
                .camera(purposeString: "PhoenixFrame uses the front camera to detect nearby motion. Camera images are not saved or transmitted."),
                .locationWhenInUse(purposeString: "PhoenixFrame uses your approximate location to display local weather. Rounded coordinates are sent to Open-Meteo when weather is enabled.")
            ]
        )
    ],
    targets: [.executableTarget(name: "AppModule")]
)
