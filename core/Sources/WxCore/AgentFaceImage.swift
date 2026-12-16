#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

/// An agent's face (AgentAvatar) as a bitmap, eyes still, for where only an image goes:
/// a native menu item (the iPhone's Assign menu can't draw a view), a menu's icon on the Mac.
/// Transparent outside the hexagon; the hexagon in the agent's colour for the theme; the eyes
/// in AgentColor.eyesHex. `side` is in points, `scale` pixels per point.
public enum AgentFaceImage {
    public static func cgImage(_ color: AgentColor, side: Double, scale: Double, dark: Bool, eyes: Bool = true) -> CGImage? {
        let pixels = max(1, Int((side * scale).rounded()))
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The grid's y is down: flip so (0, 0) is the top-left, then scale the 20-unit grid to the bitmap.
        let s = Double(pixels) / 20
        context.translateBy(x: 0, y: Double(pixels))
        context.scaleBy(x: s, y: -s)
        let path = CGMutablePath()
        for segment in AgentAvatar.hexagon {
            switch segment {
            case let .move(x, y): path.move(to: CGPoint(x: x, y: y))
            case let .line(x, y): path.addLine(to: CGPoint(x: x, y: y))
            case let .quad(cx, cy, x, y): path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            case .close: path.closeSubpath()
            }
        }
        context.addPath(path)
        context.setFillColor(cgColor(color.hex(dark: dark)))
        context.fillPath()
        if eyes {
            context.setFillColor(cgColor(AgentColor.eyesHex(dark: dark)))
            for eye in AgentAvatar.stillEyes(nil) {
                let r = eye.rect
                context.addPath(CGPath(roundedRect: CGRect(x: r.x, y: r.y, width: r.width, height: r.height),
                                       cornerWidth: eye.radius, cornerHeight: eye.radius, transform: nil))
                context.fillPath()
            }
        }
        return context.makeImage()
    }

    static func cgColor(_ hex: String) -> CGColor {
        let c = AgentColor.rgb(hex)
        return CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }
}
#endif
