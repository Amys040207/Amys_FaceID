//
//  LivenessFeatures.swift
//  Amys_FaceID
//
//  Vision-facing half of liveness: turns a `FaceRecognitionResult` into a plain,
//  Vision-free `LivenessFrame` — keeps the decision logic compilable standalone.
//

import Vision
import CoreGraphics

nonisolated enum LivenessFeatureExtractor {
    /// Never fails — a face with no landmarks still yields a frame; cues that need landmarks abstain.
    ///
    /// - Parameter frame: the full camera frame, not `result.alignedImage` (a tightly-cropped
    ///   112x112 warp with no room around the face for `DeviceBezelDetector` to see a device edge).
    static func extract(
        from result: FaceRecognitionResult, frame: CGImage, faceCrop: RenderedCrop? = nil, timestamp: Date = Date(),
        using embedder: FaceEmbedder, isKnownInMask: ([Float]) -> Bool = { _ in false }
    ) -> LivenessFrame {
        extractWithGlareOverlay(
            from: result, frame: frame, faceCrop: faceCrop, timestamp: timestamp, renderOverlay: false, using: embedder,
            isKnownInMask: isKnownInMask
        ).frame
    }

    /// `extract`, plus Face Lab's debug image of the region the glare cue measured (see `GlareCueExtractor.analyze`).
    static func extractWithGlareOverlay(
        from result: FaceRecognitionResult, frame: CGImage, faceCrop: RenderedCrop?,
        timestamp: Date = Date(), renderOverlay: Bool = true, using embedder: FaceEmbedder,
        isKnownInMask: ([Float]) -> Bool = { _ in false }
    ) -> (frame: LivenessFrame, glareOverlay: CGImage?) {
        let face = result.face
        let deviceOverlap = DeviceBezelDetector.detect(in: frame, faceBoundingBox: face.boundingBox).faceOverlapFraction
        let glareResult = faceCrop.flatMap { crop in
            var mask = glareMask(for: face, in: crop)
            let glare = GlareCueExtractor.analyze(faceCrop: crop.image, mask: mask, renderOverlay: renderOverlay)
            // A pale mask and reflections on lenses look just like glare on a phone's glass. Only checked for when glare was
            // seen, which is rare, so other frames cost nothing extra.
            guard let sample = glare?.sample, LivenessCues.glareLevel(sample) >= LivenessTuning.default.glossLevel,
                  let worn = wornArea(on: result, in: frame, crop: crop, using: embedder, isKnownInMask: isKnownInMask) else { return glare }
            mask.worn = worn
            return GlareCueExtractor.analyze(faceCrop: crop.image, mask: mask, renderOverlay: renderOverlay)
        }
        let livenessFrame = makeFrame(face: face, result: result, deviceOverlap: deviceOverlap, glare: glareResult?.sample, timestamp: timestamp)
        return (livenessFrame, glareResult?.overlay)
    }

    /// What a mask covers, with any glasses above it, or `nil` unless a mask is clearly there. Glasses alone
    /// rarely set off the glare cue, so they get no such allowance.
    static func wornArea(
        on result: FaceRecognitionResult, in frame: CGImage, crop: RenderedCrop, using embedder: FaceEmbedder,
        isKnownInMask: ([Float]) -> Bool = { _ in false }
    ) -> GlareFaceMask.WornArea? {
        let face = result.face
        guard let landmarks = face.landmarks,
              let leftEye = LandmarkGeometry.eyeCenter(pupil: landmarks.leftPupil, eye: landmarks.leftEye, imageSize: face.imageSize),
              let rightEye = LandmarkGeometry.eyeCenter(pupil: landmarks.rightPupil, eye: landmarks.rightEye, imageSize: face.imageSize)
        else { return nil }
        let aligned = FaceAligner.alignByEyes(face, from: frame) ?? result.alignedImage
        guard let embedding = try? embedder.embedding(for: aligned) else { return nil }
        // Someone who scanned themselves in a mask and matches it now is sure enough at the ordinary level.
        let similarity = isKnownInMask(embedding) ? CoveredFace.coveredSimilarity : CoveredFace.certainSimilarity
        guard (try? CoveredFace.isCovered(aligned, embedding: embedding, using: embedder, atLeast: similarity)) == true else { return nil }
        return .init(
            eyes: [leftEye, rightEye].map(crop.cropPoint(fromWorking:)), hasGlasses: FaceDetector.wearsGlasses(face, in: frame)
        )
    }

    /// The face oval the glare cue measures inside, in `crop`'s pixels. Landmarks give the real head shape; without
    /// them, an oval inset from Vision's box — never the whole crop, whose margin is all background and collar.
    static func glareMask(for face: DetectedFace, in crop: RenderedCrop) -> GlareFaceMask {
        if let landmarks = face.landmarks,
           let contourRegion = landmarks.faceContour,
           let leftEye = LandmarkGeometry.eyeCenter(pupil: landmarks.leftPupil, eye: landmarks.leftEye, imageSize: face.imageSize),
           let rightEye = LandmarkGeometry.eyeCenter(pupil: landmarks.rightPupil, eye: landmarks.rightEye, imageSize: face.imageSize) {
            let toCrop = { (point: CGPoint) in crop.cropPoint(fromWorking: point) }
            let contour = LandmarkGeometry.imagePoints(of: contourRegion, imageSize: face.imageSize).map(toCrop)
            let brows = [landmarks.leftEyebrow, landmarks.rightEyebrow]
                .compactMap { $0 }
                .flatMap { LandmarkGeometry.imagePoints(of: $0, imageSize: face.imageSize) }
                .map(toCrop)
            let eyeOutlines = [landmarks.leftEye, landmarks.rightEye].compactMap { $0 }.map {
                LandmarkGeometry.imagePoints(of: $0, imageSize: face.imageSize).map(toCrop)
            }
            let innerMouth = landmarks.innerLips.map {
                LandmarkGeometry.imagePoints(of: $0, imageSize: face.imageSize).map(toCrop)
            } ?? []
            if let mask = GlareFaceMask.fit(
                contour: contour, brows: brows, eyes: (toCrop(leftEye), toCrop(rightEye)),
                eyeOutlines: eyeOutlines, innerMouth: innerMouth
            ) {
                return mask
            }
        }
        return GlareFaceMask.faceBox(crop.cropRect(fromWorking: face.boundingBox))
    }

    private static func makeFrame(
        face: DetectedFace, result: FaceRecognitionResult, deviceOverlap: CGFloat?, glare: GlareSample?, timestamp: Date
    ) -> LivenessFrame {
        guard let landmarks = face.landmarks else {
            return LivenessFrame(
                timestamp: timestamp, landmarks: [], interocularDistance: nil,
                yaw: face.yaw,
                leftEyeAspectRatio: nil, rightEyeAspectRatio: nil,
                noseOffsetRatio: nil,
                hasReliableLandmarks: false,
                deviceOverlapFraction: deviceOverlap,
                glare: glare
            )
        }

        let imageSize = face.imageSize
        let points = LandmarkGeometry.allPoints(from: landmarks, imageSize: imageSize)
        let interocular = LandmarkGeometry.interocularDistance(from: landmarks, imageSize: imageSize)
        let leftEAR = landmarks.leftEye.flatMap { LandmarkGeometry.eyeAspectRatio(of: $0, imageSize: imageSize) }
        let rightEAR = landmarks.rightEye.flatMap { LandmarkGeometry.eyeAspectRatio(of: $0, imageSize: imageSize) }

        let eyeLeft = LandmarkGeometry.eyeCenter(pupil: landmarks.leftPupil, eye: landmarks.leftEye, imageSize: imageSize)
        let eyeRight = LandmarkGeometry.eyeCenter(pupil: landmarks.rightPupil, eye: landmarks.rightEye, imageSize: imageSize)

        var noseOffsetRatio: CGFloat?
        if let interocular, interocular > 0, let eyeLeft, let eyeRight,
           let nose = landmarks.nose, let noseCenter = LandmarkGeometry.centroid(of: nose, imageSize: imageSize) {
            let eyeMidX = (eyeLeft.x + eyeRight.x) / 2
            noseOffsetRatio = (noseCenter.x - eyeMidX) / interocular
        }

        return LivenessFrame(
            timestamp: timestamp,
            landmarks: points,
            interocularDistance: interocular,
            yaw: face.yaw,
            leftEyeAspectRatio: leftEAR, rightEyeAspectRatio: rightEAR,
            noseOffsetRatio: noseOffsetRatio,
            hasReliableLandmarks: result.alignmentTier == .fivePoint,
            deviceOverlapFraction: deviceOverlap,
            glare: glare
        )
    }
}
