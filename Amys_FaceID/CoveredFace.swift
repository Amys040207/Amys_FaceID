//
//  CoveredFace.swift
//  Amys_FaceID
//
//  Recognises someone wearing a mask from their ordinary, uncovered scan. A mask makes Vision guess where the nose and
//  mouth are, which throws off the usual alignment, so the face is lined up by its eyes alone and compared again.
//  Covered faces score lower, so they get their own threshold, and only when a mask is really there. Thresholds were
//  measured with tools/mask_eval.swift.
//

import CoreGraphics
import Foundation

nonisolated enum CoveredFace {
    /// What a covered face must reach at the default match threshold. A stricter match threshold raises it by the same
    /// amount; a looser one never lowers it.
    private static let baseThreshold: Float = 0.35
    private static let defaultMatchThreshold: Float = 0.63
    /// Drawing a mask over a face that already wears one barely changes its embedding; on a bare face it changes a lot.
    static let coveredSimilarity: Float = 0.7
    /// Sure enough of the mask to ignore its shine in the liveness check: glare across the mouth can pass for a mask at 0.7.
    static let certainSimilarity: Float = 0.8

    /// The same, against a scan that was itself made with a mask on. Higher, since the mask makes everyone more alike: of
    /// 8,468 pairs of masked strangers the closest reached 0.43.
    private static let baseScanThreshold: Float = 0.5

    static func threshold(forMatchThreshold matchThreshold: Float, maskedScan: Bool = false) -> Float {
        (maskedScan ? baseScanThreshold : baseThreshold) + max(0, matchThreshold - defaultMatchThreshold)
    }

    /// A masked face lined up by its eyes.
    struct Reading {
        let embedding: [Float]
        let aligned: CGImage
        /// In the working frame's pixels.
        let eyes: [CGPoint]
    }

    /// `nil` if no mask is worn or the eyes weren't placed reliably. A mask throws off where Vision looks for the eyes, more
    /// so further away, so when the first try fails it looks again up close, with the box nudged and grown around the face.
    /// At a normal sitting distance that took usable faces from 107 to 151 of 171.
    static func reading(
        of face: DetectedFace, in frame: CGImage, isFar: Bool = false, closeUp: () -> RenderedCrop?, using embedder: FaceEmbedder
    ) -> Reading? {
        guard embedder.requiresAlignment else { return nil }
        let whole = RenderedCrop(image: frame, workingRect: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        // From far away the frame has too few pixels of the face, so only the close-up will do.
        if !isFar, let reading = reading(of: face, in: whole, using: embedder) { return reading }
        guard let crop = closeUp(),
              let found = (try? FaceDetector.detectFaces(in: crop.image))?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }
        if let reading = reading(of: found, in: crop, using: embedder) { return reading }
        let box = found.normalizedBoundingBox
        let boxes = [1, 1.15, 1.3].flatMap { scale in
            [-0.1, 0, 0.1].map { shift in
                box.insetBy(dx: box.width * (1 - scale) / 2, dy: box.height * (1 - scale) / 2).offsetBy(dx: 0, dy: box.height * shift)
            }
        }
        for candidate in FaceDetector.landmarks(in: crop.image, boxes: boxes) {
            if let reading = reading(of: candidate, in: crop, using: embedder) { return reading }
        }
        return nil
    }

    private static func reading(of face: DetectedFace, in crop: RenderedCrop, using embedder: FaceEmbedder) -> Reading? {
        guard let (image, eyes) = FaceAligner.alignByEyes(face, from: crop.image),
              let embedding = try? embedder.embedding(for: image),
              (try? isCovered(image, embedding: embedding, using: embedder)) == true else { return nil }
        return Reading(embedding: embedding, aligned: image, eyes: eyes.map(crop.workingPoint(fromCrop:)))
    }

    static func isCovered(_ aligned: CGImage, embedding: [Float], using embedder: FaceEmbedder, atLeast similarity: Float = coveredSimilarity) throws -> Bool {
        guard embedder.requiresAlignment, let masked = drawMask(on: aligned) else { return false }
        return FaceEmbedding.cosineSimilarity(embedding, try embedder.embedding(for: masked)) >= similarity
    }

    /// Paints a plain surgical mask on a canonically aligned face.
    private static func drawMask(on image: CGImage) -> CGImage? {
        let size = FaceAligner.outputSize
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        // Top-left origin, to match the alignment template's coordinates.
        context.translateBy(x: 0, y: CGFloat(size))
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(red: 0.55, green: 0.75, blue: 0.9, alpha: 1)
        context.move(to: CGPoint(x: 14, y: 64))
        context.addQuadCurve(to: CGPoint(x: 56, y: 58), control: CGPoint(x: 40, y: 62))
        context.addQuadCurve(to: CGPoint(x: 98, y: 64), control: CGPoint(x: 72, y: 62))
        context.addQuadCurve(to: CGPoint(x: 56, y: 116), control: CGPoint(x: 96, y: 112))
        context.addQuadCurve(to: CGPoint(x: 14, y: 64), control: CGPoint(x: 16, y: 112))
        context.fillPath()
        return context.makeImage()
    }
}

/// Works out a face's masked reading the first time it's asked for, and only once per frame.
nonisolated final class MaskedFace: @unchecked Sendable {
    private let lock = NSLock()
    private var compute: (() -> CoveredFace.Reading?)?
    private var result: CoveredFace.Reading?

    init(_ compute: @escaping () -> CoveredFace.Reading?) { self.compute = compute }

    var reading: CoveredFace.Reading? {
        lock.withLock {
            if let compute {
                result = compute()
                self.compute = nil
            }
            return result
        }
    }
}
