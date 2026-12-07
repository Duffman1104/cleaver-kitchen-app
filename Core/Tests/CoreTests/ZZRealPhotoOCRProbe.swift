#if os(macOS)
import XCTest
import Vision
import AppKit
@testable import Core

final class ZZRealPhotoOCRProbe: XCTestCase {
    func testRealPhotos() throws {
        guard let dir = ProcessInfo.processInfo.environment["CK_OCR_DIR"] else { throw XCTSkip("no CK_OCR_DIR") }
        for name in ["ckimport-potatoes.png", "ckimport-curry.jpg"] {
            let img = NSImage(contentsOfFile: dir + "/" + name)!
            let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate; req.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: cg).perform([req])
            let lines = (req.results ?? []).compactMap { o -> OCRLine? in
                guard let t = o.topCandidates(1).first?.string else { return nil }
                let b = o.boundingBox
                return OCRLine(text: t, minX: b.minX, maxX: b.maxX, minY: 1 - b.maxY, maxY: 1 - b.minY)
            }
            let ordered = OCRLayout.orderedLines(lines)
            let d = PhotoRecipeText.draft(fromLines: lines)
            print("=== \(name): \(lines.count) observations")
            print("--- ORDERED\n" + ordered.joined(separator: "\n"))
            print("--- TAGS\n" + PhotoRecipeText.classify(ordered.joined(separator: "\n")).map { "[\($0.role.rawValue)] \($0.text)" }.joined(separator: "\n"))
            print("--- DRAFT title=\(d.title) serves=\(d.servings as Any) prep=\(d.prepMinutes as Any) cook=\(d.cookMinutes as Any) total=\(d.totalMinutes as Any)")
            print("ingredients \(d.ingredients.count):"); d.ingredients.forEach { print("  - \($0.originalText)  {q=\($0.quantity as Any) u=\($0.unit ?? "-") item=\($0.item)}") }
            print("steps \(d.steps.count):"); d.steps.forEach { print("  \($0.order + 1). \($0.text)") }
            print("summary: \(d.summary ?? "-")\nnotes: \(d.notes ?? "-")")
        }
    }
}
#endif
