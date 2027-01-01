import SwiftUI

/// Authentic vector brand emblem for WristX / WristReddit (zero emojis, crisp at any watchOS/iOS DPI).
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
                Circle()
                    .fill(AppBrand.accentColor)
                RedditSnooMark(size: size * 0.78)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }
}

private struct XMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Exact official geometric X emblem normalized on a 24x24 grid
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var path = Path()
        // Outer hollow diagonal + solid stroke polygon
        path.move(to: pt(18.244, 2.25))
        path.addLine(to: pt(21.552, 2.25))
        path.addLine(to: pt(14.325, 10.51))
        path.addLine(to: pt(22.827, 21.75))
        path.addLine(to: pt(16.17, 21.75))
        path.addLine(to: pt(10.956, 14.933))
        path.addLine(to: pt(4.99, 21.75))
        path.addLine(to: pt(1.68, 21.75))
        path.addLine(to: pt(9.41, 12.915))
        path.addLine(to: pt(1.254, 2.25))
        path.addLine(to: pt(8.08, 2.25))
        path.addLine(to: pt(12.793, 8.481))
        path.closeSubpath()

        // Inner hollow parallelogram cutout (even-odd or reversed winding)
        path.move(to: pt(17.083, 19.77))
        path.addLine(to: pt(18.916, 19.77))
        path.addLine(to: pt(7.084, 4.126))
        path.addLine(to: pt(5.117, 4.126))
        path.closeSubpath()

        return path
    }
}

private struct RedditSnooMark: View {
    let size: CGFloat

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height

            // Ears
            let earR = w * 0.13
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.06, y: h * 0.39, width: earR * 2, height: earR * 2)),
                with: .color(.white)
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.94 - earR * 2, y: h * 0.39, width: earR * 2, height: earR * 2)),
                with: .color(.white)
            )

            // Antenna stem + tip
            var antenna = Path()
            antenna.move(to: CGPoint(x: w * 0.50, y: h * 0.34))
            antenna.addLine(to: CGPoint(x: w * 0.57, y: h * 0.14))
            antenna.addLine(to: CGPoint(x: w * 0.74, y: h * 0.18))
            ctx.stroke(antenna, with: .color(.white), style: StrokeStyle(lineWidth: max(1.1, w * 0.065), lineCap: .round, lineJoin: .round))

            let tipR = w * 0.095
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.77 - tipR, y: h * 0.19 - tipR, width: tipR * 2, height: tipR * 2)),
                with: .color(.white)
            )

            // Head oval
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.14, y: h * 0.32, width: w * 0.72, height: h * 0.54)),
                with: .color(.white)
            )

            // Eyes
            let eyeR = w * 0.08
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.35 - eyeR, y: h * 0.56 - eyeR, width: eyeR * 2, height: eyeR * 2)),
                with: .color(AppBrand.accentColor)
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: w * 0.65 - eyeR, y: h * 0.56 - eyeR, width: eyeR * 2, height: eyeR * 2)),
                with: .color(AppBrand.accentColor)
            )

            // Smooth bezier smile
            var smile = Path()
            smile.move(to: CGPoint(x: w * 0.35, y: h * 0.71))
            smile.addQuadCurve(to: CGPoint(x: w * 0.65, y: h * 0.71), control: CGPoint(x: w * 0.50, y: h * 0.80))
            ctx.stroke(smile, with: .color(AppBrand.accentColor), style: StrokeStyle(lineWidth: max(1.0, w * 0.06), lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}
