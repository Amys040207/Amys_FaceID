//
//  FaceLook.swift
//  faceid_macos
//
//  Something worn that changes a face enough to need its own scan. Each look is stored as a separate enrolled face named
//  after its person ("Alex (mask)"), so matching is unchanged and a look can be switched off or deleted on its own.
//

import Foundation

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

    var iconNames: [String] {
        switch self {
        case .glasses: return ["eyeglasses"]
        case .mask: return ["facemask.fill"]
        case .glassesAndMask: return ["eyeglasses", "facemask.fill"]
        }
    }

    /// Opening line of this look's scan.
    var scanInstruction: String {
        switch self {
        case .glasses: return tr("Keep your glasses on\nand look at the camera")
        case .mask: return tr("Keep your mask on\nand look at the camera")
        case .glassesAndMask: return tr("Keep your glasses and mask on\nand look at the camera")
        }
    }

    private var suffix: String { " (\(rawValue))" }

    func name(for person: String) -> String { person + suffix }

    /// The look a stored name stands for, or `nil` for someone's plain face.
    static func look(ofName name: String) -> FaceLook? {
        allCases.first { name.hasSuffix($0.suffix) }
    }
}
