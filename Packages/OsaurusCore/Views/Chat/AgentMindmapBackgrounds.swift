//
//  AgentMindmapBackgrounds.swift
//  osaurus
//
//  The Agent Mindmap's background scenes, drawn in code: a dinosaur
//  extinction with a falling meteor, a flower field, Matrix rain, snow
//  with Santa, an underwater reef and a starry sky. Each scene draws a
//  soft veil over itself so the map's names, clouds and buttons stay
//  readable. These scenes draw their own art, so they use fixed colors
//  rather than theme roles (the theme lint exempts this file).
//

import SwiftUI

/// Draws one scene, animated unless Reduce Motion is on.
struct AgentMindmapBackgroundView: View {
    let background: AgentMindmapBackground
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if background != .none {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    AgentMindmapScene(background: background, time: time, veil: veil).draw(&context, size)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// The theme's canvas color, laid over the scene.
    private var veil: Color { theme.surface.canvas.opacity(theme.isDark ? 0.42 : 0.5) }
}

/// One frame of a scene. Positions come from a fixed seed, so the scene
/// looks the same every time and only the moving parts change with `time`.
struct AgentMindmapScene {
    let background: AgentMindmapBackground
    let time: TimeInterval
    let veil: Color

    func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        switch background {
        case .none: return
        case .extinction: extinction(&context, size)
        case .flowers: flowers(&context, size)
        case .matrix: matrix(&context, size)
        case .snow: snow(&context, size)
        case .reef: reef(&context, size)
        case .stars:
            // Already black, so no veil: the stars stay dots on black.
            stars(&context, size)
            return
        }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(veil))
    }

    // MARK: Helpers

    /// A repeatable pseudo-random sequence.
    private struct Dice {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 2_862_933_555_777_941_757 &+ 1 }
        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state % 100_000) / 100_000
        }
        mutating func next(_ range: ClosedRange<Double>) -> Double {
            range.lowerBound + next() * (range.upperBound - range.lowerBound)
        }
    }

    private func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }

    private func sky(_ context: inout GraphicsContext, _ size: CGSize, _ stops: [(UInt32, CGFloat)]) {
        let gradient = Gradient(
            stops: stops.map { .init(color: rgb($0.0), location: $0.1) })
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// Where a looping thing is at `time`: 0..<1 along its cycle.
    private func cycle(_ speed: Double, _ offset: Double) -> Double {
        (time * speed + offset).truncatingRemainder(dividingBy: 1)
    }

    // MARK: Scenes

    private func extinction(_ context: inout GraphicsContext, _ size: CGSize) {
        sky(&context, size, [(0x3A0606, 0), (0x8E1B0E, 0.45), (0xD9531E, 0.75), (0xF2A03D, 1)])
        // Ash clouds.
        var dice = Dice(7)
        for _ in 0 ..< 14 {
            let x = dice.next() * size.width
            let y = dice.next(0.05 ... 0.5) * size.height
            let w = dice.next(90 ... 220)
            context.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: w, height: w * 0.28)), with: .color(rgb(0x2A0505, 0.45)))
        }
        // The meteor and its trail, looping across the sky.
        let t = cycle(0.12, 0)
        let head = CGPoint(x: size.width * (1.1 - 0.9 * t), y: size.height * (-0.1 + 0.75 * t))
        let tail = CGPoint(x: head.x + size.width * 0.28, y: head.y - size.height * 0.24)
        var trail = Path()
        trail.move(to: head)
        trail.addLine(to: tail)
        context.stroke(
            trail, with: .linearGradient(
                Gradient(colors: [rgb(0xFFF3B0, 0.95), rgb(0xFF7A1A, 0)]), startPoint: head, endPoint: tail),
            style: StrokeStyle(lineWidth: 10, lineCap: .round))
        context.fill(circle(head, 22), with: .color(rgb(0xFFB347, 0.55)))
        context.fill(circle(head, 11), with: .color(rgb(0xFFF8DC)))
        // Ground with volcanoes and dinosaur silhouettes.
        let ground = size.height * 0.82
        context.fill(
            Path(CGRect(x: 0, y: ground, width: size.width, height: size.height - ground)), with: .color(rgb(0x1A0303)))
        for (fx, fw) in [(0.18, 0.16), (0.72, 0.2)] {
            var peak = Path()
            let x = size.width * fx
            peak.move(to: CGPoint(x: x, y: ground))
            peak.addLine(to: CGPoint(x: x + size.width * fw / 2, y: ground - size.height * 0.16))
            peak.addLine(to: CGPoint(x: x + size.width * fw, y: ground))
            context.fill(peak, with: .color(rgb(0x120202)))
            context.fill(
                circle(CGPoint(x: x + size.width * fw / 2, y: ground - size.height * 0.16), 7),
                with: .color(rgb(0xFF5A1F, 0.9)))
        }
        for dx in [0.36, 0.5, 0.9] {
            dinosaur(&context, at: CGPoint(x: size.width * dx, y: ground), scale: size.height / 700)
        }
    }

    private func dinosaur(_ context: inout GraphicsContext, at foot: CGPoint, scale: CGFloat) {
        let s = max(scale, 0.6)
        var body = Path()
        body.addEllipse(in: CGRect(x: foot.x - 26 * s, y: foot.y - 40 * s, width: 52 * s, height: 26 * s))
        body.addRect(CGRect(x: foot.x - 18 * s, y: foot.y - 22 * s, width: 6 * s, height: 22 * s))
        body.addRect(CGRect(x: foot.x + 10 * s, y: foot.y - 22 * s, width: 6 * s, height: 22 * s))
        body.move(to: CGPoint(x: foot.x + 18 * s, y: foot.y - 34 * s))
        body.addLine(to: CGPoint(x: foot.x + 34 * s, y: foot.y - 66 * s))
        body.addLine(to: CGPoint(x: foot.x + 42 * s, y: foot.y - 62 * s))
        body.addLine(to: CGPoint(x: foot.x + 26 * s, y: foot.y - 26 * s))
        body.move(to: CGPoint(x: foot.x - 24 * s, y: foot.y - 32 * s))
        body.addLine(to: CGPoint(x: foot.x - 56 * s, y: foot.y - 44 * s))
        body.addLine(to: CGPoint(x: foot.x - 24 * s, y: foot.y - 22 * s))
        context.fill(body, with: .color(rgb(0x0D0101)))
    }

    private func flowers(_ context: inout GraphicsContext, _ size: CGSize) {
        sky(&context, size, [(0xBFE8FF, 0), (0xDDF4C8, 0.4), (0x6FBF4A, 0.62), (0x3E8E2E, 1)])
        let petals: [UInt32] = [0xF25C9A, 0xFFD23F, 0xFFFFFF, 0x9B5DE5, 0xFF6B35, 0x4CC9F0, 0xEF476F]
        var dice = Dice(21)
        // Far flowers are small, near ones large.
        for _ in 0 ..< 160 {
            let y = dice.next(0.5 ... 1.0) * size.height
            let depth = (y / size.height - 0.5) / 0.5
            let x = dice.next() * size.width
            let r = 3 + depth * 9
            let color = petals[Int(dice.next() * Double(petals.count)) % petals.count]
            let sway = sin(time * 1.2 + Double(x) * 0.01) * 2 * depth
            let center = CGPoint(x: x + sway, y: y)
            var stem = Path()
            stem.move(to: center)
            stem.addLine(to: CGPoint(x: center.x, y: center.y + r * 2.2))
            context.stroke(stem, with: .color(rgb(0x2E6B22, 0.8)), lineWidth: max(1, r / 4))
            for i in 0 ..< 6 {
                let angle = Double(i) * .pi / 3
                let p = CGPoint(x: center.x + cos(angle) * r * 0.8, y: center.y + sin(angle) * r * 0.8)
                context.fill(circle(p, r * 0.55), with: .color(rgb(color)))
            }
            context.fill(circle(center, r * 0.45), with: .color(rgb(0xFFE066)))
        }
    }

    private func matrix(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(rgb(0x000000)))
        let cell: CGFloat = 18
        let columns = Int(size.width / cell) + 1
        let rows = Int(size.height / cell) + 2
        let glyphs = Array("アイウエオカキクケコサシスセソ0123456789Z:.=*+")
        var dice = Dice(99)
        for column in 0 ..< columns {
            let speed = dice.next(0.25 ... 0.7)
            let offset = dice.next()
            let head = cycle(speed / Double(rows) * 14, offset) * Double(rows + 12) - 6
            for row in 0 ..< rows {
                let distance = head - Double(row)
                guard distance >= 0, distance < 16 else { continue }
                let glyphIndex = Int(dice.next() * Double(glyphs.count) + time * 3) % glyphs.count
                let shade = distance < 1 ? rgb(0xD8FFD8) : rgb(0x00FF41, max(0.08, 1 - distance / 16))
                let text = Text(String(glyphs[glyphIndex])).font(.system(size: 14, design: .monospaced)).foregroundColor(shade)
                context.draw(text, at: CGPoint(x: CGFloat(column) * cell + cell / 2, y: CGFloat(row) * cell))
            }
        }
    }

    private func snow(_ context: inout GraphicsContext, _ size: CGSize) {
        sky(&context, size, [(0x0B1B3A, 0), (0x1F3B6B, 0.6), (0x3C5A8C, 1)])
        context.fill(circle(CGPoint(x: size.width * 0.85, y: size.height * 0.14), 34), with: .color(rgb(0xFFF7D6, 0.9)))
        // Santa's sleigh crossing the sky.
        let sx = size.width * (cycle(0.05, 0.1) * 1.3 - 0.15)
        let sy = size.height * 0.16 + sin(time * 1.5) * 6
        santa(&context, at: CGPoint(x: sx, y: sy))
        // Snow hills.
        var hills = Path()
        hills.move(to: CGPoint(x: 0, y: size.height))
        hills.addLine(to: CGPoint(x: 0, y: size.height * 0.86))
        hills.addQuadCurve(
            to: CGPoint(x: size.width * 0.5, y: size.height * 0.88),
            control: CGPoint(x: size.width * 0.25, y: size.height * 0.76))
        hills.addQuadCurve(
            to: CGPoint(x: size.width, y: size.height * 0.84),
            control: CGPoint(x: size.width * 0.75, y: size.height * 0.98))
        hills.addLine(to: CGPoint(x: size.width, y: size.height))
        context.fill(hills, with: .color(rgb(0xE8F1FF)))
        // Falling flakes.
        var dice = Dice(5)
        for _ in 0 ..< 180 {
            let x0 = dice.next() * size.width
            let speed = dice.next(0.04 ... 0.1)
            let y = cycle(speed, dice.next()) * (size.height + 20) - 10
            let x = x0 + sin(time * 0.8 + x0) * 12
            let r = dice.next(1.2 ... 3.2)
            context.fill(circle(CGPoint(x: x, y: y), r), with: .color(rgb(0xFFFFFF, 0.9)))
        }
    }

    private func santa(_ context: inout GraphicsContext, at p: CGPoint) {
        // Two reindeer, then the sleigh with Santa.
        for dx in [70.0, 40.0] {
            var deer = Path()
            deer.addEllipse(in: CGRect(x: p.x + dx, y: p.y - 4, width: 18, height: 8))
            deer.addRect(CGRect(x: p.x + dx + 14, y: p.y - 12, width: 3, height: 10))
            context.fill(deer, with: .color(rgb(0x6B4226)))
        }
        var sleigh = Path()
        sleigh.move(to: CGPoint(x: p.x - 22, y: p.y))
        sleigh.addLine(to: CGPoint(x: p.x + 18, y: p.y))
        sleigh.addQuadCurve(to: CGPoint(x: p.x + 22, y: p.y - 10), control: CGPoint(x: p.x + 24, y: p.y - 2))
        sleigh.addLine(to: CGPoint(x: p.x + 16, y: p.y - 6))
        sleigh.addLine(to: CGPoint(x: p.x - 22, y: p.y - 6))
        sleigh.closeSubpath()
        context.fill(sleigh, with: .color(rgb(0xC1121F)))
        context.fill(circle(CGPoint(x: p.x - 4, y: p.y - 12), 6), with: .color(rgb(0xD7263D)))
        context.fill(circle(CGPoint(x: p.x - 4, y: p.y - 20), 4.5), with: .color(rgb(0xF6D2B8)))
        context.fill(circle(CGPoint(x: p.x - 4, y: p.y - 24), 3), with: .color(rgb(0xFFFFFF)))
        var reins = Path()
        reins.move(to: CGPoint(x: p.x + 18, y: p.y - 6))
        reins.addLine(to: CGPoint(x: p.x + 40, y: p.y))
        context.stroke(reins, with: .color(rgb(0xF2C14E, 0.8)), lineWidth: 1)
    }

    private func reef(_ context: inout GraphicsContext, _ size: CGSize) {
        sky(&context, size, [(0x1FA2C9, 0), (0x0E6BA8, 0.45), (0x0A3D78, 0.8), (0x06264F, 1)])
        // Light rays.
        for i in 0 ..< 5 {
            var ray = Path()
            let x = size.width * (0.1 + 0.2 * CGFloat(i))
            ray.move(to: CGPoint(x: x, y: 0))
            ray.addLine(to: CGPoint(x: x + 40, y: 0))
            ray.addLine(to: CGPoint(x: x + 120 + CGFloat(sin(time * 0.3 + Double(i))) * 20, y: size.height))
            ray.addLine(to: CGPoint(x: x + 40, y: size.height))
            context.fill(ray, with: .color(rgb(0xBFF4FF, 0.08)))
        }
        // Bubbles.
        var dice = Dice(33)
        for _ in 0 ..< 40 {
            let x = dice.next() * size.width
            let y = size.height * (1 - cycle(dice.next(0.05 ... 0.12), dice.next()))
            context.stroke(circle(CGPoint(x: x, y: y), dice.next(2 ... 7)), with: .color(rgb(0xDFF9FF, 0.6)), lineWidth: 1)
        }
        // Fish swimming both ways.
        let fishColors: [UInt32] = [0xFF9F1C, 0xFF4D6D, 0xFFE66D, 0x7BF1A8, 0xC77DFF, 0x4D9DE0]
        for i in 0 ..< 16 {
            let right = i % 2 == 0
            let t = cycle(dice.next(0.03 ... 0.07), dice.next())
            let x = size.width * (right ? t * 1.2 - 0.1 : 1.1 - t * 1.2)
            let y = dice.next(0.1 ... 0.78) * size.height + sin(time * 2 + Double(i)) * 6
            fish(&context, at: CGPoint(x: x, y: y), size: dice.next(10 ... 22), color: fishColors[i % fishColors.count], right: right)
        }
        // The reef: sand and coral.
        var sand = Path()
        sand.move(to: CGPoint(x: 0, y: size.height))
        sand.addLine(to: CGPoint(x: 0, y: size.height * 0.9))
        sand.addQuadCurve(
            to: CGPoint(x: size.width, y: size.height * 0.88), control: CGPoint(x: size.width * 0.5, y: size.height * 0.8))
        sand.addLine(to: CGPoint(x: size.width, y: size.height))
        context.fill(sand, with: .color(rgb(0xE9D8A6)))
        let coralColors: [UInt32] = [0xFF6F91, 0xFF9671, 0xB983FF, 0xF9C74F, 0x43D9A3]
        for i in 0 ..< 12 {
            let x = size.width * (CGFloat(i) + 0.5) / 12
            let base = size.height * (0.9 + 0.04 * CGFloat(i % 3))
            let h = dice.next(40 ... 110)
            let color = rgb(coralColors[i % coralColors.count])
            if i % 3 == 0 {
                // Branching coral.
                var branch = Path()
                branch.move(to: CGPoint(x: x, y: base))
                branch.addLine(to: CGPoint(x: x, y: base - h))
                branch.move(to: CGPoint(x: x, y: base - h * 0.5))
                branch.addLine(to: CGPoint(x: x - 18, y: base - h * 0.8))
                branch.move(to: CGPoint(x: x, y: base - h * 0.6))
                branch.addLine(to: CGPoint(x: x + 20, y: base - h * 0.9))
                context.stroke(branch, with: .color(color), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            } else {
                // Brain coral and sea fans.
                context.fill(
                    Path(ellipseIn: CGRect(x: x - h * 0.4, y: base - h * 0.6, width: h * 0.8, height: h * 0.6)),
                    with: .color(color))
            }
        }
        // Seaweed swaying.
        for i in 0 ..< 8 {
            let x = size.width * (CGFloat(i) + 0.2) / 8
            var weed = Path()
            weed.move(to: CGPoint(x: x, y: size.height))
            let sway = CGFloat(sin(time + Double(i))) * 14
            weed.addQuadCurve(
                to: CGPoint(x: x + sway, y: size.height * 0.72), control: CGPoint(x: x - sway, y: size.height * 0.86))
            context.stroke(weed, with: .color(rgb(0x2A9D5B, 0.9)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
    }

    private func fish(
        _ context: inout GraphicsContext, at p: CGPoint, size s: CGFloat, color: UInt32, right: Bool
    ) {
        let d: CGFloat = right ? 1 : -1
        var body = Path()
        body.addEllipse(in: CGRect(x: p.x - s, y: p.y - s * 0.5, width: 2 * s, height: s))
        body.move(to: CGPoint(x: p.x - d * s * 0.9, y: p.y))
        body.addLine(to: CGPoint(x: p.x - d * s * 1.6, y: p.y - s * 0.5))
        body.addLine(to: CGPoint(x: p.x - d * s * 1.6, y: p.y + s * 0.5))
        body.closeSubpath()
        context.fill(body, with: .color(rgb(color)))
        context.fill(circle(CGPoint(x: p.x + d * s * 0.55, y: p.y - s * 0.1), s * 0.1), with: .color(rgb(0x101010)))
    }

    private func stars(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(rgb(0x000000)))
        var dice = Dice(11)
        for i in 0 ..< 320 {
            let p = CGPoint(x: dice.next() * size.width, y: dice.next() * size.height)
            let r = dice.next(0.5 ... 1.8)
            // A slow twinkle, each star on its own phase.
            let twinkle = 0.55 + 0.45 * sin(time * 1.3 + Double(i))
            context.fill(circle(p, r), with: .color(rgb(0xFFFFFF, twinkle)))
        }
    }
}
