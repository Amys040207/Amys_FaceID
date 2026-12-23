//
//  enrollment_selftest.swift
//  faceid_macos (tools)
//
//  Offline, camera-free test for guided enrollment: replays head movements (with Vision-like
//  angle jitter) against the real EnrollmentCapture and checks how long the ring takes to fill.
//
//      swiftc -O -parse-as-library -o /tmp/enrollment_selftest \
//        faceid_macos/Localization.swift \
//        faceid_macos/FaceEmbedder.swift \
//        faceid_macos/Onboarding/EnrollmentCapture.swift \
//        tools/enrollment_selftest.swift \
//      && /tmp/enrollment_selftest
//

import Foundation

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var x = state
        x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33
        return x
    }
}

/// Head angles in radians at `t` seconds: x is right, y is up.
typealias Movement = (Double) -> (x: Double, y: Double)

/// Looks ahead for a second, then rolls round at `radius`, one lap per `lap` seconds.
func circle(radius: Double, lap: Double) -> Movement {
    { t in
        guard t > 1 else { return (0, 0) }
        let ramp = min((t - 1) / 0.4, 1)
        let angle = 2 * Double.pi * (t - 1) / lap
        return (radius * ramp * sin(angle), radius * ramp * cos(angle))
    }
}

/// - Returns: seconds until complete, or `nil` if it never finished.
func run(_ move: Movement, isMasked: Bool = false, fps: Double = 15, dropEvery: Int = 0, embedding: (Double) -> [Float] = { _ in [1, 0, 0] },
         limit: Double = 30, seed: UInt64) -> (time: Double?, capture: EnrollmentCapture) {
    var random = SeededRandom(state: seed)
    let start = ContinuousClock.now
    var capture = EnrollmentCapture(isMasked: isMasked, startingAt: start)
    var frame = 0
    while Double(frame) / fps < limit {
        let t = Double(frame) / fps
        let now = start + .seconds(t)
        frame += 1
        if dropEvery > 0, frame.isMultiple(of: dropEvery) { continue }
        let head = move(t)
        func jitter() -> Double { Double.random(in: -0.02...0.02, using: &random) }
        capture.track(yaw: Float(-head.x + jitter()), pitch: Float(-head.y + jitter()), at: now)
        let quality = Float.random(in: 0.3...0.6, using: &random)
        guard let pose = capture.wantedPose(quality: quality, at: now) else { continue }
        capture.add(.init(embedding: embedding(t), pose: pose, quality: quality, capturedAt: Date(),
                          yaw: capture.yaw!, pitch: capture.pitch!), at: now)
        if capture.isComplete { return (t, capture) }
    }
    return (nil, capture)
}

@main struct SelfTest {
    static func main() {
        var failed = false
        func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            print("\(passed ? "PASS" : "FAIL"): \(name)\(detail.isEmpty ? "" : " (\(detail))")")
            if !passed { failed = true }
        }
        func worst(_ move: @escaping Movement, fps: Double = 15, dropEvery: Int = 0) -> Double? {
            var slowest = 0.0
            for seed in 1...50 {
                guard let time = run(move, fps: fps, dropEvery: dropEvery, seed: UInt64(seed)).time else { return nil }
                slowest = max(slowest, time)
            }
            return slowest
        }
        func label(_ time: Double?) -> String { time.map { String(format: "worst of 50: %.1fs", $0) } ?? "never finished" }

        let steady = worst(circle(radius: 0.32, lap: 4))
        check("one unhurried 4s lap fills the ring without pausing", (steady ?? 99) <= 5.5, label(steady))
        let quick = worst(circle(radius: 0.32, lap: 2.5))
        check("a brisk 2.5s lap works", (quick ?? 99) <= 6, label(quick))
        let slowMac = worst(circle(radius: 0.32, lap: 4), fps: 8)
        check("a slow Mac at 8 fps works", (slowMac ?? 99) <= 6, label(slowMac))
        let drops = worst(circle(radius: 0.32, lap: 4), dropEvery: 4)
        check("losing every 4th frame works", (drops ?? 99) <= 6, label(drops))
        let small = worst(circle(radius: 0.13, lap: 4))
        check("small movements still finish as the requirement relaxes", (small ?? 99) <= 20, label(small))

        let still = run({ _ in (0, 0) }, seed: 1)
        check("a head that never turns never completes", still.time == nil && still.capture.coveredPoses.isEmpty,
              "\(still.capture.coveredPoses.count) sectors")
        let oneSide = run({ t in t > 1 ? (0.32, 0) : (0, 0) }, seed: 1)
        check("holding one side never completes", oneSide.time == nil, "\(oneSide.capture.coveredPoses.count) sectors")
        let extreme = run({ t in t > 1 ? (0.9, 0) : (0, 0) }, seed: 1)
        check("turns past the safe limit are never sampled", extreme.capture.coveredPoses.isEmpty)
        // Someone else's face from t=2 on: orthogonal embedding.
        let swapped = run(circle(radius: 0.32, lap: 4), embedding: { $0 < 1.5 ? [1, 0, 0] : [0, 1, 0] }, seed: 1)
        check("a different person partway through is rejected", swapped.time == nil,
              "\(swapped.capture.coveredPoses.count) sectors")

        // How Vision reads a masked face held still: looking down by about 24°.
        let masked = run({ _ in (0.15, 0.42) }, isMasked: true, seed: 1)
        check("a masked face only has to look at the camera", (masked.time ?? 99) <= 6, label(masked.time))
        let maskedSwap = run({ _ in (0.15, 0.42) }, isMasked: true, embedding: { $0 < 1.5 ? [1, 0, 0] : [0, 1, 0] }, seed: 1)
        check("a different masked person partway through is rejected", maskedSwap.time == nil)

        let done = run(circle(radius: 0.32, lap: 4), seed: 3).capture
        check("center anchors the template", done.samples[.center]?.count == EnrollmentCapture.centerSamples,
              "\(done.allSamples.count) samples")
        print(failed ? "\nSelf-test FAILED." : "\nAll enrollment self-tests passed.")
        exit(failed ? 1 : 0)
    }
}
