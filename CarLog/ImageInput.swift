import AVFoundation
import SwiftUI
import UIKit
import Vision

enum ImageInput {
    @MainActor
    static func jpeg(_ image: UIImage) -> Data? {
        let width = image.size.width
        let height = image.size.height
        guard width > 0, height > 0 else { return nil }
        let scale = min(1, 1300 / max(width, height))
        let target = CGSize(width: width * scale, height: height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.76)
    }

    static func recognize(_ data: Data) async -> [ScanValue] {
        await Task.detached(priority: .userInitiated) { () -> [ScanValue] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(data: data, options: [:])
            guard (try? handler.perform([request])) != nil,
                  let pattern = try? NSRegularExpression(pattern: "[0-9](?:[0-9,. ]{0,12}[0-9])?") else { return [] }
            var found = Set<ScanValue>()
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let text = candidate.string
                let unit: Distance? = text.localizedCaseInsensitiveContains("km") ? .km
                    : (text.localizedCaseInsensitiveContains("mi") ? .mi : nil)
                for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    guard let range = Range(match.range, in: text) else { continue }
                    let grouped = text[range].replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: " ", with: ",")
                    let parts = grouped.split(separator: ",")
                    let digits = parts.count > 1 && parts.dropFirst().allSatisfy({ $0.count == 3 })
                        ? parts.joined() : String(parts.first ?? "")
                    if (3...7).contains(digits.count), let number = Double(digits),
                       number > 0, Backup.validMileage((unit ?? .km).asKM(number)) {
                        found.insert(ScanValue(number: number, unit: unit))
                    }
                }
            }
            return Array(found.sorted { $0.number > $1.number }.prefix(8))
        }.value
    }

    @MainActor
    static func authorizeCamera() async -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return false }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            return await AVCaptureDevice.requestAccess(for: .video)
        }
        return AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }
}

struct ScanValue: Hashable, Sendable {
    let number: Double
    let unit: Distance?
}

struct CameraPicker: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: self.finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void
        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { self.finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            self.finish(info[.originalImage] as? UIImage)
        }
    }
}
