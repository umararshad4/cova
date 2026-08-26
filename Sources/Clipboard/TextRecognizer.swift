import AppKit
import Vision

/// Pulls text out of an image with Vision.
///
/// On-device, no entitlement and no TCC prompt. `VNRecognizeTextRequestRevision3` and
/// `automaticallyDetectsLanguage` are both macOS 13.0, which is exactly this app's floor, so no
/// availability guard is needed.
final class TextRecognizer: @unchecked Sendable {
    static let shared = TextRecognizer()

    /// Serial: `.accurate` on a 4K screenshot is hundreds of milliseconds, and running several at
    /// once is how an app that draws a notch ends up in the "why is my fan on" threads.
    private let queue = DispatchQueue(label: App.queue("ocr"), qos: .utility)

    private init() {}

    /// Skipped above these, because the cost is superlinear and the payoff is not.
    static let maxBytes = 20 * 1_024 * 1_024
    static let maxPixels = 8_000

    func recognize(_ data: Data, completion: @escaping @MainActor (String?) -> Void) {
        guard data.count <= Self.maxBytes else {
            Task { @MainActor in completion(nil) }
            return
        }
        // Honest, and cheap: OCR on battery-saver mode is exactly the kind of background work Low
        // Power Mode exists to stop.
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            Task { @MainActor in completion(nil) }
            return
        }
        queue.async {
            guard let image = NSImage(data: data),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  cgImage.width <= Self.maxPixels, cgImage.height <= Self.maxPixels
            else {
                Task { @MainActor in completion(nil) }
                return
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.revision = VNRecognizeTextRequestRevision3
            request.automaticallyDetectsLanguage = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                Debug.log("ocr: \(error.localizedDescription)")
                Task { @MainActor in completion(nil) }
                return
            }
            let text = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            Task { @MainActor in completion(text.isEmpty ? nil : text) }
        }
    }
}
