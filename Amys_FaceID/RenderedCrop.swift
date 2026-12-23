//
//  RenderedCrop.swift
//  Amys_FaceID
//

import CoreGraphics

/// A native-resolution crop plus the region of the working frame (`CameraFrame.image`, top-left origin) it covers,
/// so points measured on the working frame — face landmarks — can be placed on the crop's pixels.
nonisolated struct RenderedCrop {
    let image: CGImage
    let workingRect: CGRect

    func cropPoint(fromWorking point: CGPoint) -> CGPoint {
        guard workingRect.width > 0, workingRect.height > 0 else { return .zero }
        return CGPoint(
            x: (point.x - workingRect.minX) * CGFloat(image.width) / workingRect.width,
            y: (point.y - workingRect.minY) * CGFloat(image.height) / workingRect.height
        )
    }

    func cropRect(fromWorking rect: CGRect) -> CGRect {
        let origin = cropPoint(fromWorking: rect.origin)
        let far = cropPoint(fromWorking: CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(x: origin.x, y: origin.y, width: far.x - origin.x, height: far.y - origin.y)
    }

    func workingPoint(fromCrop point: CGPoint) -> CGPoint {
        CGPoint(
            x: workingRect.minX + point.x * workingRect.width / CGFloat(image.width),
            y: workingRect.minY + point.y * workingRect.height / CGFloat(image.height)
        )
    }
}
