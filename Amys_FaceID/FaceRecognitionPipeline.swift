//
//  FaceRecognitionPipeline.swift
//  Amys_FaceID
//
//  Only place that should construct a FaceEmbedder — keeps all consumers in sync.
//

import Foundation
import CoreGraphics
import Observation

nonisolated struct FaceRecognitionResult {
    let embedding: [Float]
    /// What was actually fed to the embedder, for debug UIs to inspect.
    let alignedImage: CGImage
    let alignmentTier: AlignmentTier
    let quality: Float?
    let face: DetectedFace
    let masked: MaskedFace
    /// Slow, so only asked when it decides something.
    let wearsSunglasses: @Sendable () -> Bool
}

nonisolated enum FaceRecognitionPipelineError: LocalizedError {
    case noFaceDetected
    case alignmentFailed

    var errorDescription: String? {
        switch self {
        case .noFaceDetected: return tr("No face detected in frame.")
        case .alignmentFailed: return tr("Could not align the detected face.")
        }
    }
}

/// `@Observable` so the debug UI can surface which embedder is active.
@Observable
@MainActor
final class FaceRecognitionPipeline {
    nonisolated let embedder: FaceEmbedder

    /// Set when ArcFace failed to load (see tools/convert_arcface.py) and the weaker Vision feature-print embedder is in use instead.
    private(set) var usingFallbackEmbedder: Bool
    private(set) var fallbackReason: String?

    init() {
        do {
            embedder = try ArcFaceEmbedder()
            usingFallbackEmbedder = false
            fallbackReason = nil
        } catch {
            embedder = VisionFeaturePrintEmbedder()
            usingFallbackEmbedder = true
            fallbackReason = error.localizedDescription
        }
    }

    /// `nonisolated` so callers can run detect/align/embed from a background task instead of blocking the main actor.
    /// - Parameter previousBoundingBox: previous frame's selected box, if any — lets a continuous scanner keep selection "stuck" to the same person instead of re-picking every frame.
    nonisolated func recognize(in cameraFrame: CameraFrame, preferNear previousBoundingBox: CGRect? = nil) throws -> FaceRecognitionResult {
        let frame = cameraFrame.image
        let faces = try FaceDetector.detectFaces(in: frame)
        if let face = Self.selectDominantFace(in: faces, preferNear: previousBoundingBox) {
            return try recognize(face, in: frame, camera: cameraFrame)
        }
        // Vision boxes a masked face tighter than a bare one, so at the same distance it can fall short of the cutoff.
        guard let face = Self.selectDominantFace(
            in: faces, preferNear: previousBoundingBox, minimumWidth: Self.minimumProminentFaceWidth * Self.maskedWidthRatio
        ) else { throw FaceRecognitionPipelineError.noFaceDetected }
        let result = try recognize(face, in: frame, camera: cameraFrame)
        guard result.masked.reading != nil || isCovered(result) else {
            throw FaceRecognitionPipelineError.noFaceDetected
        }
        return result
    }

    /// Aligns and embeds an already-chosen face; enrollment uses this to bypass the prominence filter so a too-small face reads as "move closer" rather than "nobody there".
    nonisolated func recognize(_ face: DetectedFace, in frame: CGImage, camera: CameraFrame? = nil) throws -> FaceRecognitionResult {
        let inputImage: CGImage
        let tier: AlignmentTier
        if embedder.requiresAlignment {
            guard let aligned = alignedUpClose(face, camera: camera) ?? FaceAligner.align(face, from: frame) else {
                throw FaceRecognitionPipelineError.alignmentFailed
            }
            inputImage = aligned.image
            tier = aligned.tier
        } else {
            guard let cropped = FaceDetector.crop(face, from: frame) else {
                throw FaceRecognitionPipelineError.alignmentFailed
            }
            inputImage = cropped
            tier = .paddedCrop
        }

        let embedding = try embedder.embedding(for: inputImage)
        return FaceRecognitionResult(
            embedding: embedding, alignedImage: inputImage, alignmentTier: tier, quality: face.quality, face: face, masked: masked(face, in: frame, camera: camera),
            wearsSunglasses: { FaceDetector.wearsSunglasses(face, in: frame) }
        )
    }

    /// Someone further away is only a few dozen pixels wide in the working frame, too few to tell people apart. The camera's
    /// own frame has three times as many, so their face is found again in a crop of that. On 220 photos placed 2.5 m away
    /// this took matches from 31% to 69%, against 73% up close.
    nonisolated private func alignedUpClose(_ face: DetectedFace, camera: CameraFrame?) -> AlignedFace? {
        guard Self.isFar(face), let camera, let crop = Self.closeUp(of: face, from: camera),
              let found = Self.largestFace(in: (try? FaceDetector.detectFaces(in: crop.image)) ?? []),
              let aligned = FaceAligner.align(found, from: crop.image), aligned.tier == .fivePoint else { return nil }
        return aligned
    }

    /// Half a face of room on every side: `renderCrop` adds the rest of that margin itself.
    nonisolated private static func closeUp(of face: DetectedFace, from camera: CameraFrame) -> RenderedCrop? {
        let box = face.boundingBox
        return CameraManager.renderCrop(from: camera, imageRect: box.insetBy(dx: -box.width * 0.27, dy: -box.height * 0.27), maxEdge: 640)
    }

    nonisolated private static func isFar(_ face: DetectedFace) -> Bool { face.normalizedBoundingBox.width < 0.17 }

    /// Whether someone is near enough to be trying to get in. Now that people metres away are recognised too, those who
    /// aren't may only be passing by, or be a picture on the wall, and shouldn't count as a failed attempt.
    nonisolated static func isAtTheMac(_ face: DetectedFace) -> Bool { face.normalizedBoundingBox.width >= 0.12 }

    /// Runs the embedder once on a blank image so its one-time setup cost isn't paid mid-scan.
    nonisolated func warmUp() {
        let size = FaceAligner.outputSize
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let blank = context.makeImage() else { return }
        _ = try? embedder.embedding(for: blank)
    }

    /// Largest face by area with no prominence cutoff — unlike `selectDominantFace`, so enrollment can tell "too far" apart from "no face".
    nonisolated static func largestFace(in faces: [DetectedFace]) -> DetectedFace? {
        faces.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
    }

    /// Below this fraction of frame width, a face is treated as a bystander, not a candidate — shared with onboarding's "move closer" prompt. `nonisolated(unsafe)` because it's read from a background-task static func that can't touch AmysFaceIDSettings' MainActor-isolated storage.
    nonisolated(unsafe) static var minimumProminentFaceWidth: Float = 0.07

    /// The cutoff's share that applies to a masked face. Boxes measured 0.82 of a bare face's in the middle and 0.7 for the
    /// smallest tenth; it also reaches down to the distance at which a scan is still accepted.
    nonisolated private static let maskedWidthRatio: Float = 0.7

    /// Max normalized-coordinate drift between frames still counted as "the same person".
    nonisolated private static let continuityDistanceTolerance: CGFloat = 0.3

    /// Picks the person actually at the camera, not a bystander: filters out faces below `minimumProminentFaceWidth`, then prefers continuity with `previousBoundingBox` over raw largest-by-area so two similarly-sized faces can't flip-flop the selection frame to frame and starve the liveness/wrong-face streaks of agreement.
    nonisolated static func selectDominantFace(in faces: [DetectedFace], preferNear previousBoundingBox: CGRect? = nil, minimumWidth: Float = minimumProminentFaceWidth) -> DetectedFace? {
        let largest = faces.map(\.normalizedBoundingBox.width).max() ?? 0
        // Someone much closer always takes over from a face in the background.
        let candidates = faces.filter { $0.normalizedBoundingBox.width >= max(CGFloat(minimumWidth), largest * 0.6) }
        guard !candidates.isEmpty else { return nil }

        if let previous = previousBoundingBox {
            let previousCenter = CGPoint(x: previous.midX, y: previous.midY)
            if let nearest = candidates.min(by: { distance(from: $0, to: previousCenter) < distance(from: $1, to: previousCenter) }),
               distance(from: nearest, to: previousCenter) < continuityDistanceTolerance {
                return nearest
            }
        }

        return candidates.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
    }

    nonisolated private static func distance(from face: DetectedFace, to point: CGPoint) -> CGFloat {
        let center = CGPoint(x: face.normalizedBoundingBox.midX, y: face.normalizedBoundingBox.midY)
        return hypot(center.x - point.x, center.y - point.y)
    }
}

nonisolated struct FaceMatch: Sendable {
    var identity: ScoredIdentity?
    /// Only looked for when the ordinary comparison fails, so false says nothing about someone it did recognise.
    var wearsMask = false
    /// How close the nearest person came, for the log.
    var closest: Float = 0
}

nonisolated struct ScoredIdentity {
    let identity: FaceIdentity
    /// Similarity against the identity's averaged template.
    let centroidSimilarity: Float
    /// Similarity against the single closest individual sample — catches
    /// cases where averaging blurred together poses that shouldn't be
    /// blended.
    let maxSampleSimilarity: Float
}

extension FaceRecognitionPipeline {
    /// Sorted by centroid similarity descending; includes stale identities (different embedder) since `bestMatch` is what excludes them from actually matching.
    nonisolated func score(_ embedding: [Float], against identities: [FaceIdentity]) -> [ScoredIdentity] {
        identities.compactMap { identity in
            guard let template = identity.template, !identity.samples.isEmpty else { return nil }
            let centroidSim = FaceEmbedding.cosineSimilarity(embedding, template)
            let maxSim = identity.samples
                .map { FaceEmbedding.cosineSimilarity(embedding, $0.embedding) }
                .max() ?? centroidSim
            return ScoredIdentity(identity: identity, centroidSimilarity: centroidSim, maxSampleSimilarity: maxSim)
        }.sorted { $0.centroidSimilarity > $1.centroidSimilarity }
    }

    /// Dark glasses hide the eyes, and people in them scored 0.4 to 0.6 against their own bare face: none of 23 real photos
    /// reached the ordinary 0.63, about a third to half reach this (scanning in them does better). No stranger did, of 13,471 pairs (the closest was 0.28); with dark lenses
    /// drawn on 4,000 other faces, about as many did as bare strangers do at 0.63 (4 and 5 of 2.2 million).
    nonisolated static func sunglassesThreshold(forMatchThreshold threshold: Float) -> Float {
        min(threshold, 0.5 + max(0, threshold - 0.63))
    }

    /// Who this is, trying again as a masked face if the ordinary comparison finds nobody.
    nonisolated func match(
        _ result: FaceRecognitionResult, against identities: [FaceIdentity], threshold: Float
    ) async -> FaceMatch {
        let scored = score(result.embedding, against: identities.filter { !$0.isEyeAlignedScan })
        let closest = scored.first?.centroidSimilarity ?? 0
        if let match = bestMatch(in: scored, threshold: threshold) {
            return FaceMatch(identity: match, wearsMask: match.identity.isCoveredScan, closest: closest)
        }
        let uncovered = identities.filter { !$0.isCoveredScan }
        let maskedScans = identities.filter(\.isEyeAlignedScan)
        return await Task.detached(priority: .userInitiated) { [self] () -> FaceMatch in
            if let match = bestMatch(
                in: score(result.embedding, against: uncovered), threshold: Self.sunglassesThreshold(forMatchThreshold: threshold)
            ), result.wearsSunglasses() {
                return FaceMatch(identity: match, closest: closest)
            }
            guard let embedding = result.masked.reading?.embedding else { return FaceMatch(closest: closest) }
            let masked = score(embedding, against: maskedScans)
            let match = bestMatch(
                in: masked,
                threshold: CoveredFace.threshold(forMatchThreshold: threshold, maskedScan: true)
            ) ?? bestMatch(in: score(embedding, against: uncovered), threshold: CoveredFace.threshold(forMatchThreshold: threshold))
            return FaceMatch(identity: match, wearsMask: true, closest: masked.first?.centroidSimilarity ?? closest)
        }.value
    }

    /// Whether an embedding belongs to someone enrolled: a masked reading against masked scans, or an ordinary one.
    nonisolated func isKnown(_ embedding: [Float], masked: Bool, among identities: [FaceIdentity], threshold: Float) -> Bool {
        bestMatch(
            in: score(embedding, against: identities.filter { $0.isEyeAlignedScan == masked }),
            threshold: masked ? CoveredFace.threshold(forMatchThreshold: threshold, maskedScan: true)
                : Self.sunglassesThreshold(forMatchThreshold: threshold)
        ) != nil
    }

    /// For scanning someone in a mask: `nil` until a mask is on and both eyes are clear.
    nonisolated func maskedEmbedding(of face: DetectedFace, in frame: CameraFrame) -> [Float]? {
        masked(face, in: frame.image, camera: frame).reading?.embedding
    }

    nonisolated private func masked(_ face: DetectedFace, in frame: CGImage, camera: CameraFrame?) -> MaskedFace {
        let embedder = self.embedder
        return MaskedFace {
            CoveredFace.reading(of: face, in: frame, isFar: camera != nil && Self.isFar(face), closeUp: {
                if let camera { return Self.closeUp(of: face, from: camera) }
                let box = face.boundingBox
                let rect = box.insetBy(dx: -box.width / 2, dy: -box.height / 2).integral
                    .intersection(CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
                return frame.cropping(to: rect).map { RenderedCrop(image: $0, workingRect: rect) }
            }, using: embedder)
        }
    }

    /// Whether a mask was worn in an already recognised frame, recorded with every enrolled sample.
    nonisolated func isCovered(_ result: FaceRecognitionResult) -> Bool {
        (try? CoveredFace.isCovered(result.alignedImage, embedding: result.embedding, using: embedder)) ?? false
    }

    /// Shared by Face Lab and FaceUnlockCoordinator so tuning stays consistent. No runner-up margin check: the same person can be enrolled multiple times under different appearances, so two of their own profiles legitimately score close together — a margin check can't tell that apart from two different people colliding.
    nonisolated func bestMatch(in scored: [ScoredIdentity], threshold: Float) -> ScoredIdentity? {
        guard let first = scored.first, !first.identity.isStale(comparedTo: embedder) else { return nil }
        guard first.centroidSimilarity >= threshold, first.maxSampleSimilarity >= threshold else { return nil }
        return first
    }
}
