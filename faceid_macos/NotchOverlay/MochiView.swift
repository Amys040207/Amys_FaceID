//
//  MochiView.swift
//  faceid_macos
//
//  The face from the app icon, alive in the notch: it looks around for you, winks when it knows you, shakes its head at a
//  stranger, and wears the glasses or mask you're wearing. Plain shapes moved by short one-off animations, so it costs
//  nothing once it holds still.
//

import SwiftUI

/// Which state of a scan the overlay is showing.
enum ScanMedia: Equatable {
    case idle
    case success
    case failure
}

/// What the mochi has on, copied from the person at the camera.
struct MochiWear: OptionSet {
    let rawValue: Int
    static let glasses = MochiWear(rawValue: 1)
    static let mask = MochiWear(rawValue: 2)
}

struct MochiView: View {
    var media: ScanMedia = .idle
    /// Where the person is, each axis -1...1 with +y down; `nil` while nobody has been found, so it looks around.
    var gaze: CGPoint? = nil
    var wear: MochiWear = []
    /// Looks around and blinks only while true.
    var isActive = false
    /// Scan brackets around the face. Too fine for the small notch slot.
    var showsFrame = false

    @State private var wander = CGPoint.zero
    @State private var isBlinking = false
    @State private var isWinking = false
    @State private var hops = 0
    @State private var shakes = 0

    /// The face is drawn in a space this wide and scaled to fit.
    private var canvas: CGFloat { showsFrame ? 150 : 120 }

    private var look: CGPoint {
        switch media {
        case .idle: return gaze ?? wander
        case .success: return .zero
        case .failure: return CGPoint(x: 0, y: 0.35)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            face
                .frame(width: canvas, height: canvas)
                .scaleEffect(side / canvas)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.72), value: look)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: media)
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: wear)
        .onChange(of: media) { _, media in react(to: media) }
        .task(id: isActive) { await liveWhileActive() }
        .accessibilityHidden(true)
    }

    // MARK: - Behaviour

    private func react(to media: ScanMedia) {
        switch media {
        case .idle:
            isWinking = false
        case .success:
            hops += 1
            isWinking = true
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.easeInOut(duration: 0.15)) { isWinking = false }
            }
        case .failure:
            shakes += 1
        }
    }

    private func liveWhileActive() async {
        guard isActive else {
            wander = .zero
            return
        }
        let glances = [CGPoint(x: -0.9, y: 0), CGPoint(x: 0.8, y: -0.4), CGPoint(x: 0.2, y: 0.3), CGPoint(x: -0.6, y: -0.5), CGPoint(x: 0.9, y: 0.1)]
        var step = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            wander = glances[step % glances.count]
            step += 1
            guard step.isMultiple(of: 3) else { continue }
            withAnimation(.easeIn(duration: 0.07)) { isBlinking = true }
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeOut(duration: 0.1)) { isBlinking = false }
        }
    }

    // MARK: - Drawing

    private var face: some View {
        ZStack {
            if showsFrame {
                ScanBrackets()
                    .stroke(.white.opacity(media == .idle ? 0.9 : 0), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: 138, height: 138)
                    .scaleEffect(media == .idle ? 1 : 1.12)
                MochiSparkles(isShown: media == .success)
            }
            head
                .offset(y: Self.sproutRoom)
                .keyframeAnimator(initialValue: Hop(), trigger: hops) { view, hop in
                    view.scaleEffect(x: hop.width, y: hop.height, anchor: .bottom).offset(y: hop.rise)
                } keyframes: { _ in
                    KeyframeTrack(\.height) {
                        CubicKeyframe(0.86, duration: 0.12)
                        SpringKeyframe(1.08, duration: 0.2)
                        CubicKeyframe(0.92, duration: 0.16)
                        SpringKeyframe(1, duration: 0.3)
                    }
                    KeyframeTrack(\.width) {
                        CubicKeyframe(1.1, duration: 0.12)
                        SpringKeyframe(0.94, duration: 0.2)
                        CubicKeyframe(1.06, duration: 0.16)
                        SpringKeyframe(1, duration: 0.3)
                    }
                    KeyframeTrack(\.rise) {
                        CubicKeyframe(0, duration: 0.12)
                        CubicKeyframe(-9, duration: 0.18)
                        CubicKeyframe(0, duration: 0.18)
                    }
                }
                .keyframeAnimator(initialValue: 0.0, trigger: shakes) { view, turn in
                    view.offset(x: turn * 6).rotationEffect(.degrees(turn * 5))
                } keyframes: { _ in
                    KeyframeTrack {
                        CubicKeyframe(-1, duration: 0.12)
                        CubicKeyframe(1, duration: 0.18)
                        CubicKeyframe(-0.8, duration: 0.18)
                        CubicKeyframe(0.5, duration: 0.16)
                        CubicKeyframe(0, duration: 0.16)
                    }
                }
        }
    }

    private var head: some View {
        ZStack {
            sprout.offset(y: -56)
            MochiBody()
                .fill(LinearGradient(colors: [.white, Color(red: 0.90, green: 0.92, blue: 1)], startPoint: .center, endPoint: .bottom))
                .frame(width: 100, height: 96)
            // Features slide further than the head turns, which reads as a round face looking that way.
            features.offset(x: look.x * 8, y: look.y * 6)
        }
        .rotationEffect(.degrees(media == .idle ? look.x * 3 : 0))
    }

    /// Two leaves that lean the other way as the head turns.
    private var sprout: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(Self.stem).frame(width: 3.6, height: 12)
            HStack(spacing: 0) {
                leaf.scaleEffect(x: -1)
                leaf
            }
            .offset(y: -7)
        }
        .rotationEffect(.degrees(media == .failure ? 14 : -look.x * 10), anchor: .bottom)
    }

    private var leaf: some View {
        UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 1, bottomTrailingRadius: 12, topTrailingRadius: 2)
            .fill(Self.leafGreen)
            .frame(width: 18, height: 12)
    }

    private var features: some View {
        ZStack {
            cheek.offset(x: -33, y: 15)
            cheek.offset(x: 33, y: 15)
            if wear.contains(.mask) {
                mask.transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                mouth.offset(y: 16)
            }
            eye(isClosed: media == .success, isLeft: true).offset(x: -18.5, y: -2)
            eye(isClosed: media == .success && !isWinking, isLeft: false).offset(x: 18.5, y: -2)
            if media == .failure { brows.transition(.opacity) }
            if wear.contains(.glasses) {
                glasses.offset(y: -1).transition(.offset(y: -26).combined(with: .opacity))
            }
        }
    }

    private var cheek: some View {
        Ellipse()
            .fill(Self.pink.opacity(media == .failure ? 0.55 : 1))
            .frame(width: 15, height: 9)
            .scaleEffect(media == .success ? 1.15 : 1)
    }

    /// Open and sparkling, or a happy closed arc.
    private func eye(isClosed: Bool, isLeft: Bool) -> some View {
        ZStack {
            ZStack {
                Ellipse().fill(Self.ink).frame(width: 16, height: 20)
                Circle().fill(.white).frame(width: 6.4).offset(x: 2.6 + look.x * 1.2, y: -4.2 + look.y)
                Circle().fill(.white).frame(width: 3).offset(x: -2.6 + look.x * 0.8, y: 4.4)
            }
            .scaleEffect(y: isBlinking || isClosed ? 0.08 : 1)
            .opacity(isClosed ? 0 : 1)
            Curve(bend: -0.9)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 4.4, lineCap: .round))
                .frame(width: 17, height: 9)
                .opacity(isClosed ? 1 : 0)
        }
    }

    /// Worried rather than angry: the inner ends rise.
    private var brows: some View {
        ZStack {
            brow.rotationEffect(.degrees(-16)).offset(x: -19)
            brow.rotationEffect(.degrees(16)).offset(x: 19)
        }
        .offset(y: -18)
    }

    private var brow: some View {
        Capsule().fill(Self.ink).frame(width: 12, height: 3.4)
    }

    private var mouth: some View {
        ZStack {
            Curve(bend: media == .failure ? -0.7 : 0.75)
                .stroke(Self.ink, style: StrokeStyle(lineWidth: 4.2, lineCap: .round))
                .frame(width: media == .failure ? 12 : 19, height: 8)
                .opacity(media == .success ? 0 : 1)
            // A wide-open smile with a tongue.
            ZStack(alignment: .bottom) {
                Self.ink
                Ellipse().fill(Self.tongue).frame(width: 15, height: 10).offset(y: 4)
            }
            .frame(width: 22, height: 14)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 11, bottomTrailingRadius: 11, topTrailingRadius: 3))
            .scaleEffect(media == .success ? 1 : 0.3, anchor: .top)
            .opacity(media == .success ? 1 : 0)
        }
    }

    private var mask: some View {
        ZStack {
            // Ear loops, running off to the sides of the face.
            Path { path in
                path.move(to: CGPoint(x: 24, y: 7))
                path.addQuadCurve(to: CGPoint(x: 2, y: 0), control: CGPoint(x: 10, y: 5))
                path.move(to: CGPoint(x: 76, y: 7))
                path.addQuadCurve(to: CGPoint(x: 98, y: 0), control: CGPoint(x: 90, y: 5))
            }
            .stroke(Self.maskEdge, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 100, height: 34)
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 8, style: .continuous)
                .fill(Self.maskFill)
                .overlay {
                    VStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { _ in Capsule().fill(Self.maskEdge).frame(width: 32, height: 1.8) }
                    }
                }
                .frame(width: 56, height: 31)
        }
        .offset(y: 24)
    }

    private var glasses: some View {
        ZStack {
            Curve(bend: -0.7).stroke(Self.frame, lineWidth: 3).frame(width: 9, height: 4).offset(y: -2)
            ForEach([-18.5, 18.5], id: \.self) { x in
                Circle()
                    .fill(.white.opacity(0.18))
                    .stroke(Self.frame, lineWidth: 3.2)
                    .frame(width: 30, height: 30)
                    .offset(x: x)
            }
        }
    }

    /// How far the head sits below the middle, making room for the sprout.
    private static let sproutRoom: CGFloat = 8
    private static let leafGreen = Color(red: 0.36, green: 0.83, blue: 0.54)
    private static let stem = Color(red: 0.24, green: 0.68, blue: 0.42)
    private static let ink = Color(red: 0.153, green: 0.188, blue: 0.420)
    private static let pink = Color(red: 1, green: 0.616, blue: 0.722)
    private static let tongue = Color(red: 1, green: 0.45, blue: 0.55)
    private static let maskFill = Color(red: 0.62, green: 0.82, blue: 1)
    private static let maskEdge = Color(red: 0.40, green: 0.65, blue: 0.93)
    private static let frame = Color(red: 0.36, green: 0.33, blue: 0.86)

    private struct Hop {
        var width = 1.0
        var height = 1.0
        var rise = 0.0
    }
}

/// `MochiView` tilting back around its top edge as the panel closes (1) and swinging flat as it opens (0).
struct TiltingMochiView: View, Animatable {
    let mochi: MochiView
    var tilt: CGFloat

    var animatableData: CGFloat {
        get { tilt }
        set { tilt = newValue }
    }

    var body: some View {
        // A spring can overshoot; tilting past flat would look wrong.
        let tilt = min(max(self.tilt, 0), 1)
        mochi
            .rotation3DEffect(.degrees(-NotchGeometry.scanDepthMaxTiltDegrees * tilt), axis: (1, 0, 0), anchor: .top)
            .opacity(1 - NotchGeometry.scanDepthFade * tilt)
    }
}

/// The app icon's soft, slightly flat-bottomed blob.
private struct MochiBody: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 234) / 556 * rect.width, y: rect.minY + (y - 248) / 536 * rect.height)
        }
        var path = Path()
        path.move(to: point(512, 248))
        path.addCurve(to: point(790, 524), control1: point(690, 248), control2: point(790, 352))
        path.addCurve(to: point(512, 784), control1: point(790, 700), control2: point(684, 784))
        path.addCurve(to: point(234, 524), control1: point(340, 784), control2: point(234, 700))
        path.addCurve(to: point(512, 248), control1: point(234, 352), control2: point(334, 248))
        path.closeSubpath()
        return path
    }
}

/// An arc across the frame: 1 sags into a smile, -1 arches.
private struct Curve: Shape {
    var bend: CGFloat
    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY - bend * rect.height / 2))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY - bend * rect.height / 2),
            control: CGPoint(x: rect.midX, y: rect.midY + bend * rect.height * 1.5)
        )
        return path
    }
}

private struct ScanBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 30, arm: CGFloat = 14
        var path = Path()
        for quarter in 0..<4 {
            var corner = Path()
            corner.move(to: CGPoint(x: -rect.width / 2, y: -rect.height / 2 + radius + arm))
            corner.addLine(to: CGPoint(x: -rect.width / 2, y: -rect.height / 2 + radius))
            corner.addArc(
                center: CGPoint(x: -rect.width / 2 + radius, y: -rect.height / 2 + radius), radius: radius,
                startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
            )
            corner.addLine(to: CGPoint(x: -rect.width / 2 + radius + arm, y: -rect.height / 2))
            path.addPath(corner, transform: CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: Double(quarter) * .pi / 2))
        }
        return path
    }
}

/// Little stars that pop out around a recognised face.
private struct MochiSparkles: View {
    let isShown: Bool
    private let stars: [(x: CGFloat, y: CGFloat, size: CGFloat, color: Color)] = [
        (-58, -44, 20, Color(red: 1, green: 0.84, blue: 0.40)),
        (60, -38, 15, Color(red: 0.55, green: 0.80, blue: 1)),
        (57, 40, 18, Color(red: 1, green: 0.84, blue: 0.40)),
        (-60, 34, 13, Color(red: 1, green: 0.62, blue: 0.76)),
    ]

    var body: some View {
        ForEach(stars.indices, id: \.self) { index in
            Image(systemName: "sparkle")
                .font(.system(size: stars[index].size, weight: .bold))
                .foregroundStyle(stars[index].color)
                .scaleEffect(isShown ? 1 : 0.1)
                .opacity(isShown ? 1 : 0)
                .offset(x: isShown ? stars[index].x : stars[index].x * 0.5, y: isShown ? stars[index].y : stars[index].y * 0.5)
                .animation(.spring(response: 0.4, dampingFraction: 0.55).delay(isShown ? 0.12 + Double(index) * 0.05 : 0), value: isShown)
        }
    }
}
