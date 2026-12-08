import Foundation
import SwiftUI
import UIKit
import Combine
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class PhotoStore: ObservableObject {
    @Published private(set) var files = [URL]()
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    private let folder: URL

    init() {
        folder = URL.applicationSupportDirectory.appendingPathComponent("FramePhotos", isDirectory: true)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { message = "Could not create photo storage: \(error.localizedDescription)" }
        reload()
    }

    private func reload() {
        files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }

    func add(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !busy else { return }
        busy = true
        defer { busy = false; reload() }
        var count = 0
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                let prefix = String(format: "%020.0f", Date().timeIntervalSince1970 * 1_000_000)
                let url = folder.appendingPathComponent("\(prefix)-\(UUID().uuidString).jpg")
                let saved = await Task.detached(priority: .utility) { Self.save(data, to: url) }.value
                if saved { count += 1 }
            } catch { continue }
        }
        message = "Imported \(count) of \(items.count) photos."
    }

    func clear() {
        guard !busy else { return }
        var failures = 0
        for file in files { do { try FileManager.default.removeItem(at: file) } catch { failures += 1 } }
        reload()
        message = failures == 0 ? "Frame copies removed; originals unchanged." : "Some copies could not be removed."
    }

    nonisolated private static func save(_ data: Data, to url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3200
              ] as CFDictionary) else { return false }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        if CGImageDestinationFinalize(dest) { return true }
        try? FileManager.default.removeItem(at: url)
        return false
    }
}
