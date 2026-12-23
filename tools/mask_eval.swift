//
//  mask_eval.swift
//  Amys_FaceID (tools)
//
//  Measures CoveredFace on photos: how often a masked person matches their uncovered scan, and how often a stranger does.
//  Uses MFR2 (real masks, github.com/aqeelanwar/MaskTheFace) and LFW, neither of which is included here. Run from a
//  folder that holds a compiled ArcFace.mlmodelc:
//
//      swiftc -O -parse-as-library -o mask_eval Amys_FaceID/{Localization,FaceEmbedder,ArcFaceEmbedder,FaceAligner,FaceDetector,CoveredFace,RenderedCrop}.swift \
//        Amys_FaceID/Liveness/LandmarkGeometry.swift tools/mask_eval.swift
//      ./mask_eval path/to/mfr2 path/to/lfw_funneled
//

import CoreGraphics
import Foundation
import ImageIO

struct Photo { let path: String, person: String, masked: Bool, isMFR2: Bool }
struct Face { let person: String, masked: Bool, isMFR2: Bool, plain: [Float]?, covered: [Float]? }
struct Scan { let person: String, center: [Float], samples: [[Float]] }

@main
enum MaskEval {
    static func main() throws {
        let mfr2 = CommandLine.arguments[1], lfw = CommandLine.arguments[2]
        let embedder = try ArcFaceEmbedder()
        var photos: [Photo] = []
        for line in try String(contentsOfFile: "\(mfr2)/mfr2_labels.txt", encoding: .utf8).split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3, let number = Int(parts[1]) else { continue }
            let file = "\(mfr2)/\(parts[0])/\(parts[0])_\(String(format: "%04d", number)).png"
            photos.append(Photo(path: file, person: key(parts[0]), masked: parts[2] != "no-mask", isMFR2: true))
        }
        for person in try FileManager.default.contentsOfDirectory(atPath: lfw).sorted() {
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: "\(lfw)/\(person)")) ?? []).filter { $0.hasSuffix(".jpg") }.sorted()
            // One photo of most people, several of those with enough to build an app-like averaged scan.
            for file in files.prefix(files.count >= 5 ? 9 : 1) {
                photos.append(Photo(path: "\(lfw)/\(person)/\(file)", person: key(person), masked: false, isMFR2: false))
            }
        }

        var faces = [Face?](repeating: nil, count: photos.count)
        let lock = NSLock()
        let work = photos
        DispatchQueue.concurrentPerform(iterations: work.count) { index in
            let face = autoreleasepool { load(work[index], embedder) }
            lock.withLock { faces[index] = face }
        }
        let all = faces.compactMap { $0 }
        let scans = Dictionary(grouping: all.filter { !$0.masked && $0.plain != nil }, by: \.person).compactMap { person, faces -> Scan? in
            guard faces[0].isMFR2 || faces.count >= 5 else { return nil }
            let samples = faces.compactMap(\.plain)
            return FaceEmbedding.average(samples).map { Scan(person: person, center: $0, samples: samples) }
        }

        let masked = all.filter(\.masked), bare = all.filter { !$0.masked }
        print("scans \(scans.count) | masked photos \(masked.count), usable \(masked.count { $0.covered != nil }) | bare photos \(bare.count), taken for masked \(bare.count { $0.covered != nil })")
        let known = Set(scans.map(\.person))
        let probes = masked.filter { known.contains($0.person) }
        report("mask, ordinary comparison", probes, scans, 0.63) { $0.plain }
        for threshold in [Float(0.30), CoveredFace.threshold(forMatchThreshold: 0.63), 0.40, 0.45] {
            report(String(format: "mask, by the eyes %.2f", threshold), probes, scans, threshold) { $0.covered }
            report(String(format: "bare taken for masked %.2f", threshold), bare.filter { $0.covered != nil }, scans, threshold) { $0.covered }
        }
    }

    static func key(_ name: String) -> String { name.lowercased().filter(\.isLetter) }

    static func report(_ title: String, _ probes: [Face], _ scans: [Scan], _ threshold: Float, _ vector: (Face) -> [Float]?) {
        var own = 0, strangers = 0, pairs = 0, fooled = Set<Int>(), names = Set<String>()
        for (index, probe) in probes.enumerated() {
            guard let vector = vector(probe) else { continue }
            for scan in scans {
                let matches = FaceEmbedding.cosineSimilarity(vector, scan.center) >= threshold
                    && scan.samples.contains { FaceEmbedding.cosineSimilarity(vector, $0) >= threshold }
                if probe.person == scan.person { own += matches ? 1 : 0; continue }
                pairs += 1
                if matches { strangers += 1; fooled.insert(index); names.insert("\(probe.person)>\(scan.person)") }
            }
        }
        print("\(title): own \(own)/\(probes.count), strangers \(strangers)/\(pairs) \(names.sorted().prefix(6))")
    }

    static func load(_ photo: Photo, _ embedder: FaceEmbedder) -> Face? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: photo.path) as CFURL, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        // MFR2 is cropped tight to the face; the detector needs some surroundings.
        if photo.isMFR2, let padded = pad(image) { image = padded }
        guard let face = try? FaceDetector.detectFaces(in: image).max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }
        let aligned = FaceAligner.align(face, from: image).flatMap { $0.tier == .fivePoint ? $0.image : nil }
        return Face(
            person: photo.person, masked: photo.masked, isMFR2: photo.isMFR2,
            plain: aligned.flatMap { try? embedder.embedding(for: $0) },
            covered: CoveredFace.reading(of: face, in: image, closeUp: { closeUp(face, in: image) }, using: embedder)?.embedding
        )
    }

    static func closeUp(_ face: DetectedFace, in image: CGImage) -> RenderedCrop? {
        let box = face.boundingBox
        let rect = box.insetBy(dx: -box.width / 2, dy: -box.height / 2).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return image.cropping(to: rect).map { RenderedCrop(image: $0, workingRect: rect) }
    }

    static func pad(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: 480, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 480))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 80, y: 80, width: 320, height: 320))
        return context.makeImage()
    }
}
