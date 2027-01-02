import SwiftUI

/// Vector brand emblem for WristX / WristReddit (zero emojis, crisp at any watchOS/iOS DPI).
struct BrandMarkView: View {
    var size: CGFloat = 14

    var body: some View {
        if AppBrand.platformName == "X" {
            XMarkShape()
                .fill(Color.white, style: FillStyle(eoFill: true))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            ZStack {
                Circle().fill(AppBrand.accentColor)
                RedditSnooMark(size: size * 0.78)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }
}

private struct XMarkShape: Shape {
    private static let outer: [(CGFloat, CGFloat)] = [
        (18.244, 2.25), (21.552, 2.25), (14.325, 10.51), (22.827, 21.75),
        (16.17, 21.75), (10.956, 14.933), (4.99, 21.75), (1.68, 21.75),
        (9.41, 12.915), (1.254, 2.25), (8.08, 2.25), (12.793, 8.481)
    ]
    private static let cutout: [(CGFloat, CGFloat)] = [
        (17.083, 19.77), (18.916, 19.77), (7.084, 4.126), (5.117, 4.126)
    ]

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        for ring in [Self.outer, Self.cutout] {
            path.addLines(ring.map { CGPoint(x: rect.minX + $0.0 * sx, y: rect.minY + $0.1 * sy) })
            path.closeSubpath()
        }
        return path
    }
}

private struct RedditSnooMark: View {
    let size: CGFloat

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            func fillOval(_ x: CGFloat, _ y: CGFloat, _ ow: CGFloat, _ oh: CGFloat, _ color: Color) {
                ctx.fill(Path(ellipseIn: CGRect(x: w * x, y: h * y, width: w * ow, height: h * oh)), with: .color(color))
            }

            // Ears, head, antenna tip
            fillOval(0.06, 0.39, 0.26, 0.26, .white)
            fillOval(0.68, 0.39, 0.26, 0.26, .white)
            var antenna = Path()
            antenna.addLines([CGPoint(x: w * 0.50, y: h * 0.34), CGPoint(x: w * 0.57, y: h * 0.14), CGPoint(x: w * 0.74, y: h * 0.18)])
            ctx.stroke(antenna, with: .color(.white), style: StrokeStyle(lineWidth: max(1.1, w * 0.065), lineCap: .round, lineJoin: .round))
            fillOval(0.675, 0.095, 0.19, 0.19, .white)
            fillOval(0.14, 0.32, 0.72, 0.54, .white)

            // Eyes & smile
            fillOval(0.27, 0.48, 0.16, 0.16, AppBrand.accentColor)
            fillOval(0.57, 0.48, 0.16, 0.16, AppBrand.accentColor)
            var smile = Path()
            smile.move(to: CGPoint(x: w * 0.35, y: h * 0.71))
            smile.addQuadCurve(to: CGPoint(x: w * 0.65, y: h * 0.71), control: CGPoint(x: w * 0.50, y: h * 0.80))
            ctx.stroke(smile, with: .color(AppBrand.accentColor), style: StrokeStyle(lineWidth: max(1.0, w * 0.06), lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}
