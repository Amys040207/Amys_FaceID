//
//  EnrollmentCapture.swift
//  faceid_macos
//
//  Decides which camera frames become face samples during guided enrollment. Built for a head that keeps moving:
//  a sector fills from the first good frame that passes through it, and later frames only improve it — nobody has
//  to stop and hold a pose. Pure logic (no camera, Vision or UI) so tools/enrollment_selftest.swift can replay
//  head movements against it.
//

import Foundation

/// One enrollment bucket — center plus the 8 compass directions. Center is captured
/// first (it calibrates the user's neutral pose); the 8 directions then fill in any order.
nonisolated enum EnrollmentPose: Int, CaseIterable, Sendable {
    case center, left, topLeft, top, topRight, right, bottomRight, bottom, bottomLeft

    /// The 8 ring sectors, clockwise starting from left.
    static let directional: [EnrollmentPose] = allCases.filter { $0 != .center }

    /// Unit vector for this sector in the ring's frame (x right, y up). `nil` for center.
    var unitVector: SIMD2<Float>? {
        guard let compassAngle else { return nil }
        let radians = Float(compassAngle * .pi / 180)
        return SIMD2(sin(radians), cos(radians))
    }

    /// Compass angle (0 = up, clockwise) this pose's ring sector is centered on. `nil` for center.
    var compassAngle: Double? {
        switch self {
        case .center: return nil
        case .left: return 270
        case .topLeft: return 315
        case .top: return 0
        case .topRight: return 45
        case .right: return 90
        case .bottomRight: return 135
        case .bottom: return 180
        case .bottomLeft: return 225
        }
    }

    /// The sectors either side on the ring. Empty for center.
    var neighbours: [EnrollmentPose] {
        let ring = Self.directional
        guard let index = ring.firstIndex(of: self) else { return [] }
        return [ring[(index + ring.count - 1) % ring.count], ring[(index + 1) % ring.count]]
    }

    /// Persisted alongside each sample so a saved identity records which
    /// pose each embedding came from.
    var name: String {
        switch self {
        case .center: return "center"
        case .left: return "left"
        case .topLeft: return "top_left"
        case .top: return "top"
        case .topRight: return "top_right"
        case .right: return "right"
        case .bottomRight: return "bottom_right"
        case .bottom: return "bottom"
        case .bottomLeft: return "bottom_left"
        }
    }

    /// Prompt shown when this sector is the one holding things up.
    var hint: String {
        switch self {
        case .center: return tr("Look straight ahead")
        case .left: return tr("Turn a little to the left")
        case .topLeft: return tr("Look up and to the left")
        case .top: return tr("Lift your chin a little")
        case .topRight: return tr("Look up and to the right")
        case .right: return tr("Turn a little to the right")
        case .bottomRight: return tr("Look down and to the right")
        case .bottom: return tr("Lower your chin a little")
        case .bottomLeft: return tr("Look down and to the left")
        }
    }
}

nonisolated struct EnrollmentCapture: Sendable {
    typealias Instant = ContinuousClock.Instant

    struct Sample: Sendable {
        let embedding: [Float]
        let pose: EnrollmentPose
        /// Carried through so an enrolled identity can report how good its samples were.
        let quality: Float?
        /// Stamped at capture, not at save — samples sit in memory across the naming
        /// (and, on first run, password) step, so a save-time stamp would be wrong.
        let capturedAt: Date
        /// Head pose at capture — center samples' angles become the neutral pose.
        let yaw: Float
        let pitch: Float
        /// Whether a mask was worn.
        var isCovered = false
        var isEyeAligned = false
    }

    // MARK: - Tuning
    //
    // Angles are radians as Vision reports them: +yaw is a left turn (matching the
    // mirrored preview), +pitch is looking down.

    static let centerSamples = 3
    static let samplesPerSector = 2
    /// Center is accepted anywhere in this generous window — it's the user's natural pose,
    /// which every direction is then measured from.
    static let centerYawWindow: Float = 0.35
    static let centerPitchWindow: Float = 0.3
    /// How far from neutral a turn has to go to count: ~12.5° sideways, ~8.5° down, ~7.5° up.
    static let yawFillDistance: Float = 0.22
    static let pitchDownFillDistance: Float = 0.15
    static let pitchUpFillDistance: Float = 0.13
    /// Past these Vision's landmarks and ArcFace's embedding degrade, and an extreme sample
    /// would drag the averaged template away from the near-frontal faces unlock actually sees.
    static let yawOuterCap: Float = 0.7
    static let pitchUpCap: Float = 0.67
    static let pitchDownCap: Float = 0.55
    /// Neutral is clamped this many fill distances inside the caps, so every sector stays reachable.
    private static let neutralClampMargin: Float = 1.25
    /// A turn counts toward a sector within 35° of it (sector centres are 45° apart).
    private static let sectorCosineThreshold: Float = 0.82
    /// Head angular speed (rad/s) limits. Center sets the neutral pose, so it wants a head at
    /// rest; sectors only reject a real flick — Vision's quality score covers motion blur.
    private static let centerMaxSpeed: Float = 0.8
    private static let sectorMaxSpeed: Float = 1.6
    /// Permissive floor for Vision's capture-quality score.
    private static let qualityFloor: Float = 0.2
    /// Vision always scores a face in a mask lower.
    private static let maskedQualityFloor: Float = 0.05
    /// Between two samples of a masked face, long enough for the head to move a little.
    private static let maskedSpacing: Duration = .milliseconds(300)
    /// Every sample after center must be at least this similar to it. Rejects junk frames or
    /// someone else leaning into view.
    private static let minimumConsistency: Float = 0.4
    /// Keeps two samples of one pose from being near-identical consecutive frames.
    private static let samePoseSpacing: Duration = .milliseconds(120)
    /// With no new sector for `relaxStart`, the required turn shrinks steadily to
    /// `relaxFloor` at `relaxEnd`, so stiff necks and odd camera angles still get through.
    private static let relaxStart: Duration = .milliseconds(2500)
    private static let relaxEnd: Duration = .seconds(8)
    private static let relaxFloor: Float = 0.55

    private static let smoothingFrames = 3
    private static let speedWindow: Duration = .milliseconds(250)
    private static let minimumSpeedBaseline: Duration = .milliseconds(80)
    private static let maxFrameGap: Duration = .milliseconds(300)

    // MARK: - State

    /// With a mask on there is no circle to roll: Vision reads the head as looking down by some 15–20° and only guesses at
    /// turns. The ring fills by itself while the person looks at the camera.
    let isMasked: Bool

    private(set) var samples: [EnrollmentPose: [Sample]] = [:]
    /// Averaged from the center samples; `nil` until center is captured.
    private(set) var neutral: (yaw: Float, pitch: Float)?
    private(set) var yaw: Float?
    private(set) var pitch: Float?
    private var speed: Float?
    private var recent: [(yaw: Float, pitch: Float)] = []
    private var history: [(yaw: Float, pitch: Float, at: Instant)] = []
    private var lastSampleAt: [EnrollmentPose: Instant] = [:]
    private var lastProgressAt: Instant
    /// Scale on the required turn, 1 or less. Once relaxing has filled a sector the scale stays
    /// there, so someone with a small range of motion only waits for it once.
    private var baseRelaxation: Float = 1

    init(isMasked: Bool = false, startingAt now: Instant = .now) {
        self.isMasked = isMasked
        lastProgressAt = now
    }

    var allSamples: [Sample] { EnrollmentPose.allCases.flatMap { samples[$0] ?? [] } }

    /// Sectors that are done: captured directly, or sitting between two captured ones — the
    /// samples either side already describe that angle, so it isn't worth asking for again.
    var coveredPoses: Set<EnrollmentPose> {
        Set(EnrollmentPose.directional.filter { pose in
            hasSample(pose) || pose.neighbours.allSatisfy(hasSample)
        })
    }

    var isComplete: Bool { neutral != nil && coveredPoses.count == EnrollmentPose.directional.count }

    private func hasSample(_ pose: EnrollmentPose) -> Bool { !(samples[pose] ?? []).isEmpty }

    // MARK: - Feeding frames

    /// Restarts the stall timer — for when capture starts later than this value was created.
    mutating func beginCapture(at now: Instant) { lastProgressAt = now }

    /// Records where the head is in this frame.
    mutating func track(yaw rawYaw: Float, pitch rawPitch: Float, at now: Instant) {
        if let last = history.last, now - last.at > Self.maxFrameGap { forgetMotion() }

        history.removeAll { now - $0.at > Self.speedWindow }
        history.append((rawYaw, rawPitch, now))
        // Measured over a short baseline: Vision's per-frame jitter would otherwise read as motion.
        if let oldest = history.first, now - oldest.at >= Self.minimumSpeedBaseline {
            speed = hypot(rawYaw - oldest.yaw, rawPitch - oldest.pitch) / Float((now - oldest.at) / .seconds(1))
        } else {
            speed = nil
        }

        // A short median drops single-frame spikes from the pose estimate with barely any lag.
        recent.append((rawYaw, rawPitch))
        if recent.count > Self.smoothingFrames { recent.removeFirst() }
        yaw = Self.median(recent.map(\.yaw))
        pitch = Self.median(recent.map(\.pitch))
    }

    /// The face is gone — live direction and motion no longer mean anything. Samples stay.
    mutating func loseFace() {
        yaw = nil
        pitch = nil
        forgetMotion()
    }

    private mutating func forgetMotion() {
        speed = nil
        recent = []
        history = []
    }

    /// Which pose the current frame would help, or `nil` if it isn't worth running the
    /// (comparatively slow) embedder on.
    func wantedPose(quality: Float?, at now: Instant) -> EnrollmentPose? {
        if isMasked { return wantedMaskedPose(quality: quality, at: now) }
        guard let yaw, let pitch, let speed, !isTooFarTurned, quality.map({ $0 >= Self.qualityFloor }) ?? true else {
            return nil
        }
        let pose: EnrollmentPose
        if neutral == nil {
            guard speed <= Self.centerMaxSpeed, abs(yaw) <= Self.centerYawWindow,
                  abs(pitch) <= Self.centerPitchWindow else { return nil }
            pose = .center
        } else {
            guard speed <= Self.sectorMaxSpeed, let sector = sector(at: now) else { return nil }
            pose = sector
        }
        if let last = lastSampleAt[pose], now - last < Self.samePoseSpacing { return nil }

        let existing = samples[pose] ?? []
        let limit = pose == .center ? Self.centerSamples : Self.samplesPerSector
        if existing.count >= limit, (quality ?? 0) <= (existing.compactMap(\.quality).min() ?? 0) { return nil }
        return pose
    }

    /// Center first, then one sample per sector around the ring.
    private func wantedMaskedPose(quality: Float?, at now: Instant) -> EnrollmentPose? {
        guard let speed, speed <= Self.sectorMaxSpeed, !isTooFarTurned, (quality ?? 1) >= Self.maskedQualityFloor else { return nil }
        if let last = lastSampleAt.values.max(), now - last < Self.maskedSpacing { return nil }
        return neutral == nil ? .center : EnrollmentPose.directional.first { !hasSample($0) }
    }

    /// Adds a sample, or swaps out the pose's worst one once it has enough.
    /// - Returns: whether the ring moved forward (center done, or a new sector covered).
    @discardableResult
    mutating func add(_ sample: Sample, at now: Instant) -> Bool {
        if let reference = FaceEmbedding.average((samples[.center] ?? []).map(\.embedding)),
           FaceEmbedding.cosineSimilarity(sample.embedding, reference) < Self.minimumConsistency {
            return false
        }
        let coveredBefore = coveredPoses.count
        let hadNeutral = neutral != nil
        let currentRelaxation = relaxation(at: now)
        let pose = sample.pose
        var kept = samples[pose] ?? []
        kept.append(sample)
        if kept.count > (pose == .center ? Self.centerSamples : Self.samplesPerSector),
           let worst = kept.indices.min(by: { (kept[$0].quality ?? 0) < (kept[$1].quality ?? 0) }) {
            kept.remove(at: worst)
        }
        samples[pose] = kept
        lastSampleAt[pose] = now

        if pose == .center, neutral == nil, kept.count == Self.centerSamples {
            neutral = Self.neutralPose(from: kept)
        }
        let progressed = coveredPoses.count > coveredBefore || (!hadNeutral && neutral != nil)
        if progressed {
            if hadNeutral { baseRelaxation = currentRelaxation }
            lastProgressAt = now
        }
        return progressed
    }

    // MARK: - Geometry

    /// Head turn away from neutral in the ring's frame (x right, y up), scaled so length 1 is
    /// exactly the distance a sector needs. `nil` before center has set neutral.
    func turn(at now: Instant) -> SIMD2<Float>? {
        guard !isMasked, let neutral, let yaw, let pitch else { return nil }
        let relax = relaxation(at: now)
        // Vision inverts both axes vs. the screen: +yaw turns left, +pitch looks down.
        let pitchDelta = pitch - neutral.pitch
        let pitchScale = pitchDelta < 0 ? Self.pitchUpFillDistance : Self.pitchDownFillDistance
        return SIMD2(-(yaw - neutral.yaw) / (Self.yawFillDistance * relax), -pitchDelta / (pitchScale * relax))
    }

    var isTooFarTurned: Bool {
        guard let yaw, let pitch else { return false }
        if isMasked { return abs(yaw) >= Self.yawOuterCap }
        return abs(yaw) >= Self.yawOuterCap || pitch <= -Self.pitchUpCap || pitch >= Self.pitchDownCap
    }

    /// The sector to ask for by name once progress has stalled: the uncovered one closest to
    /// where the head already points, so the hint is always the smallest next move.
    func stalledPose(at now: Instant) -> EnrollmentPose? {
        guard !isMasked, neutral != nil, now - lastProgressAt > Self.relaxStart else { return nil }
        let covered = coveredPoses
        let missing = EnrollmentPose.directional.filter { !covered.contains($0) }
        guard let turn = turn(at: now) else { return missing.first }
        return missing.max { alignment(turn, $0) < alignment(turn, $1) }
    }

    private func relaxation(at now: Instant) -> Float {
        let stalled = now - lastProgressAt
        guard stalled > Self.relaxStart else { return baseRelaxation }
        let progress = Float(min((stalled - Self.relaxStart) / (Self.relaxEnd - Self.relaxStart), 1))
        return max(baseRelaxation - (1 - Self.relaxFloor) * progress, Self.relaxFloor)
    }

    private func alignment(_ turn: SIMD2<Float>, _ pose: EnrollmentPose) -> Float {
        guard let axis = pose.unitVector else { return 0 }
        return (turn * axis).sum()
    }

    /// The sector the head is turned far enough into. Uncovered ones win over ones that are
    /// already lit, so "roughly that way" fills the gap next door.
    private func sector(at now: Instant) -> EnrollmentPose? {
        guard let turn = turn(at: now) else { return nil }
        let length = (turn * turn).sum().squareRoot()
        guard length > 0 else { return nil }
        let reached = EnrollmentPose.directional.filter {
            let reach = alignment(turn, $0)
            return reach >= 1 && reach / length >= Self.sectorCosineThreshold
        }
        let covered = coveredPoses
        let missing = reached.filter { !covered.contains($0) }
        return (missing.isEmpty ? reached : missing).max { alignment(turn, $0) < alignment(turn, $1) }
    }

    private static func neutralPose(from centers: [Sample]) -> (yaw: Float, pitch: Float) {
        let n = Float(centers.count)
        let yaw = centers.map(\.yaw).reduce(0, +) / n
        let pitch = centers.map(\.pitch).reduce(0, +) / n
        // Clamped so a strongly off-axis neutral can't push a direction past the caps.
        let yawLimit = yawOuterCap - yawFillDistance * neutralClampMargin
        let upLimit = pitchUpCap - pitchUpFillDistance * neutralClampMargin
        let downLimit = pitchDownCap - pitchDownFillDistance * neutralClampMargin
        return (min(max(yaw, -yawLimit), yawLimit), min(max(pitch, -upLimit), downLimit))
    }

    private static func median(_ values: [Float]) -> Float {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
