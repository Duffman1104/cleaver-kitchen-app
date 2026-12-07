import Core
import UIKit
import Vision

/// On-device text recognition for spec §5.1 "From a photo": a cookbook page
/// or handwritten card → Vision OCR → the LLM (here, heuristic) extractor.
enum PhotoOCR {
    enum PhotoOCRError: Error {
        case invalidImage
    }

    /// Recognized text in reading order: multi-column cookbook layouts are
    /// read column by column (see `OCRLayout`).
    static func recognizeText(in image: UIImage) async throws -> String {
        OCRLayout.orderedLines(try await recognizeLines(in: image)).joined(separator: "\n")
    }

    /// Raw Vision lines with top-left normalized boxes.
    static func recognizeLines(in image: UIImage) async throws -> [OCRLine] {
        guard let cgImage = image.cgImage else {
            throw PhotoOCRError.invalidImage
        }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                // Vision boxes are bottom-left origin; OCRLayout wants top-left.
                let lines = observations.compactMap { o -> OCRLine? in
                    guard let text = o.topCandidates(1).first?.string else { return nil }
                    let b = o.boundingBox
                    return OCRLine(text: text, minX: b.minX, maxX: b.maxX, minY: 1 - b.maxY, maxY: 1 - b.minY)
                }
                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(
                cgImage: cgImage,
                orientation: cgOrientation(from: image.imageOrientation)
            )
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func cgOrientation(from uiOrientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch uiOrientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
