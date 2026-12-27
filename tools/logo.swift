// Draws the logo: every size of the app icon, and the figure in the menu bar. Usage: swift tools/logo.swift
//
// This file is the source of the logo. Change the shapes or colours here and run it again; don't edit what it writes.
import AppKit
import SwiftUI

/// A dancer in four shapes, on a canvas of 1024 with y pointing down.
enum Figure {
    static let head = (centre: CGPoint(x: 458, y: 281), radius: CGFloat(72))
    /// How thick the limbs are. Any thicker, and the gaps at the head and the knee close up at 16 pixels.
    static let line: CGFloat = 88
    /// Each is a start, two control points and an end.
    static let limbs: [[CGPoint]] = [
        // Both arms, in one sweep.
        [(246, 378), (380, 520), (650, 451), (768, 253)],
        // The leg that stands.
        [(485, 450), (531.67, 554.67), (480.33, 662.67), (331, 774)],
        // The leg that kicks, bent at the knee.
        [(500, 456), (747, 444), (853, 628), (606, 701)],
    ].map { $0.map { CGPoint(x: $0.0, y: $0.1) } }

    /// The figure in the middle of a box, as tall as asked.
    static func path(height: CGFloat, centre: CGPoint) -> CGPath {
        let lines = CGMutablePath()
        for l in limbs {
            lines.move(to: l[0])
            lines.addCurve(to: l[3], control1: l[1], control2: l[2])
        }
        let round = CGRect(origin: head.centre, size: .zero).insetBy(dx: -head.radius, dy: -head.radius)
        let whole = lines.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 1).union(CGPath(ellipseIn: round, transform: nil))
        let box = whole.boundingBoxOfPath, scale = height / box.height
        var place = CGAffineTransform(translationX: centre.x, y: centre.y).scaledBy(x: scale, y: scale).translatedBy(x: -box.midX, y: -box.midY)
        return whole.copy(using: &place)!
    }
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func colour(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let violet = colour(0x7C3AED), pink = colour(0xFF5C8A), white = colour(0xFFFFFF)

/// Apple's grid for a Mac icon: a plate of 824 on a canvas of 1024, with the rest left clear.
func icon(_ side: Int) -> Data {
    let g = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(side))
    g.scaleBy(x: CGFloat(side) / 1024, y: -CGFloat(side) / 1024)
    g.saveGState()
    g.addPath(RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath)
    g.clip()
    g.drawLinearGradient(CGGradient(colorsSpace: space, colors: [violet, pink] as CFArray, locations: nil)!, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 924, y: 924), options: [])
    g.restoreGState()
    // Bigger where there are few pixels.
    g.addPath(Figure.path(height: side <= 32 ? 660 : 580, centre: CGPoint(x: 512, y: 512)))
    g.setFillColor(white)
    g.fillPath()
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}

/// The figure alone. The menu bar colours it.
func menuFigure() -> String {
    var d = ""
    func add(_ letter: String, _ points: CGPoint...) { d += letter + points.map { String(format: "%.2f %.2f", $0.x, $0.y) }.joined(separator: " ") }
    Figure.path(height: 16, centre: CGPoint(x: 9, y: 9)).applyWithBlock { element in
        let e = element.pointee, p = e.points
        switch e.type {
        case .moveToPoint: add("M", p[0])
        case .addLineToPoint: add("L", p[0])
        case .addQuadCurveToPoint: add("Q", p[0], p[1])
        case .addCurveToPoint: add("C", p[0], p[1], p[2])
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"18\" height=\"18\" viewBox=\"0 0 18 18\"><path d=\"\(d)\"/></svg>\n"
}

let assets = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Dancify/Assets.xcassets").standardized
for side in [16, 32, 64, 128, 256, 512, 1024] {
    try! icon(side).write(to: assets.appending(path: "AppIcon.appiconset/icon_\(side).png"))
}
try! menuFigure().write(to: assets.appending(path: "MenuFigure.imageset/figure.svg"), atomically: true, encoding: .utf8)
print("Drew the logo into \(assets.path)")
