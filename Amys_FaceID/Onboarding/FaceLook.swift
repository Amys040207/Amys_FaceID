//
//  FaceLook.swift
//  Amys_FaceID
//
//  Something worn that changes a face enough to need its own scan. Each look is stored as a separate enrolled face named
//  after its person ("Alex (mask)"), so matching is unchanged and a look can be switched off or deleted on its own.
//

import SwiftUI

nonisolated enum FaceLook: String, CaseIterable, Identifiable {
    case glasses
    case mask
    case glassesAndMask = "glasses + mask"

    var coversMouth: Bool { self != .glasses }

    var id: Self { self }

    var title: String {
        switch self {
        case .glasses: return tr("Glasses")
        case .mask: return tr("Mask")
        case .glassesAndMask: return tr("Both")
        }
    }

    /// The app icon's mochi with this look on.
    var imageName: String {
        switch self {
        case .glasses: return "LookGlasses"
        case .mask: return "LookMask"
        case .glassesAndMask: return "LookBoth"
        }
    }

    /// Opening line of this look's scan.
    var scanInstruction: String {
        switch self {
        case .glasses: return tr("Keep your glasses on\nand look at the camera")
        case .mask: return tr("Look at the camera\nand move your head a little")
        case .glassesAndMask: return tr("Look at the camera\nand move your head a little")
        }
    }

    private var suffix: String { " (\(rawValue))" }

    func name(for person: String) -> String { person + suffix }

    /// The look a stored name stands for, or `nil` for someone's plain face.
    static func look(ofName name: String) -> FaceLook? {
        allCases.first { name.hasSuffix($0.suffix) }
    }
}

/// The mochi wearing a look, with a green tick once that look has been scanned.
struct FaceLookIcon: View {
    let look: FaceLook
    let isScanned: Bool
    let size: CGFloat

    var body: some View {
        Image(look.imageName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if isScanned {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.white, .green)
                        .offset(x: size * 0.1, y: size * 0.04)
                }
            }
            .accessibilityHidden(true)
    }
}
