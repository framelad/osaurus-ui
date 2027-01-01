//
//  AgentMindmapBackgrounds.swift
//  osaurus
//
//  The Agent Mindmap's background scenes, drawn in code: a dinosaur
//  extinction with a falling meteor, a flower field, Matrix rain, snow
//  with Santa, an underwater reef and a starry sky. Scenes draw at full
//  strength; the map keeps its names, clouds and buttons readable on
//  opaque plates. These scenes draw their own art, so they use fixed
//  colors rather than theme roles (the theme lint exempts this file).
//

import AppKit
import CoreText
import SwiftUI

/// Draws one scene, animated unless Reduce Motion is on.
struct AgentMindmapBackgroundView: View {
    let background: AgentMindmapBackground
    /// Where the fitted map draws its agents, so a scene's subject can
    /// stand clear of them.
    var covered: [CGRect] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if background != .none {
            let covered = covered
            TimelineView(.animation(minimumInterval: background.frameInterval, paused: reduceMotion)) { timeline in
                // A still scene holds a moment where its subject is in view.
                let time = reduceMotion ? 3 : timeline.date.timeIntervalSinceReferenceDate
                Canvas(opaque: true) { context, size in
                    AgentMindmapScene(background: background, time: time, covered: covered).draw(&context, size)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension AgentMindmapBackground {
    /// Matrix rain steps a cell at a time and flowers sway slowly, so both
    /// need fewer frames.
    fileprivate var frameInterval: Double { self == .matrix || self == .flowers ? 1.0 / 15 : 1.0 / 30 }

    /// The theme's canvas color with any translucency removed, for the
    /// plates that keep the map readable over a scene.
    static func plate(_ canvas: Color) -> Color {
        guard let color = NSColor(canvas).usingColorSpace(.sRGB) else { return canvas }
        return Color(nsColor: color.withAlphaComponent(1))
    }
}

/// The Matrix scene's glyphs, each resolved once to an outline and kept
/// for every later frame.
enum AgentMindmapMatrixGlyphs {
    static let characters = Array("アイウエオカキクケコサシスセソタチツテト0123456789Z:=*+")
    static let cell: CGFloat = 18

    /// Outlines centered on the origin, y down.
    static let outlines: [Path] = {
        // These outlines are artwork in fixed cells, not resizable chat text.
        guard let font = CTFontCreateUIFontForLanguage(.userFixedPitch, ThemeGlyphSize.medium.points, nil)
        else { return [] }
        return characters.compactMap { character in
            let string = NSAttributedString(string: String(character), attributes: [.font: font])
            let line = CTLineCreateWithAttributedString(string)
            guard let run = (CTLineGetGlyphRuns(line) as? [CTRun])?.first else { return nil }
            var glyph = CGGlyph()
            CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { return nil }
            let runFont = value as! CTFont
            guard let outline = CTFontCreatePathForGlyph(runFont, glyph, nil) else { return nil }
            let box = outline.boundingBoxOfPath
            let flip = CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: -box.midX, y: -box.midY)
            return Path(outline).applying(flip)
        }
    }()
}

/// One frame of a scene. Positions come from a fixed seed, so the scene
/// looks the same every time and only the moving parts change with `time`.
struct AgentMindmapScene {
    let background: AgentMindmapBackground
    let time: TimeInterval
    var covered: [CGRect] = []

    func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        switch background {
        case .none: return
        case .extinction: extinction(&context, size)
        case .flowers: flowers(&context, size)
        case .matrix: matrix(&context, size)
        case .snow: snow(&context, size)
        case .reef: reef(&context, size)
        case .stars: stars(&context, size)
        }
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
        let gradient = Gradient(stops: stops.map { .init(color: rgb($0.0), location: $0.1) })
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
    }

    private func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { p($0.0, $0.1) })
        path.closeSubpath()
        return path
    }

    private func line(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { p($0.0, $0.1) })
        return path
    }

    private func pen(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func glow(_ context: inout GraphicsContext, _ center: CGPoint, _ radius: CGFloat, _ hex: UInt32, _ alpha: Double) {
        context.fill(
            circle(center, radius),
            with: .radialGradient(
                Gradient(colors: [rgb(hex, alpha), rgb(hex, 0)]), center: center, startRadius: 0, endRadius: radius))
    }

    /// Where a looping thing is at `time`: 0..<1 along its cycle.
    private func cycle(_ speed: Double, _ offset: Double) -> Double {
        (time * speed + offset).truncatingRemainder(dividingBy: 1)
    }

    /// A context whose origin is `origin`, scaled by `scale`.
    private func placed(_ context: GraphicsContext, at origin: CGPoint, scale: CGFloat) -> GraphicsContext {
        var layer = context
        layer.translateBy(x: origin.x, y: origin.y)
        layer.scaleBy(x: scale, y: scale)
        return layer
    }

    // MARK: Extinction

    private func extinction(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        sky(&context, size, [(0x3D0508, 0), (0x9E140C, 0.4), (0xE2421A, 0.72), (0xFFA23A, 0.92)])
        let ground = h * 0.88
        glow(&context, p(w * 0.5, ground), h * 0.6, 0xFFC04D, 0.55)

        // Smoke banks.
        var dice = Dice(7)
        var smoke = Path()
        for _ in 0 ..< 10 {
            let x = dice.next() * w
            let y = dice.next(0.04 ... 0.45) * h
            let r = dice.next(50 ... 110)
            for i in 0 ..< 4 {
                let k = CGFloat(i)
                smoke.addPath(oval(x + k * r * 0.55, y + (i % 2 == 0 ? 0 : -r * 0.12), r * 0.6, r * (0.22 + 0.05 * (k.truncatingRemainder(dividingBy: 2)))))
            }
        }
        context.fill(smoke, with: .color(rgb(0x2B0406, 0.5)))

        // Smaller meteors, then the great one.
        for i in 0 ..< 5 {
            let t = cycle(0.16 + 0.03 * Double(i), dice.next())
            let start = w * dice.next(0.3 ... 1.3)
            meteor(&context, head: p(start - w * 0.6 * t, h * (-0.05 + 0.9 * t)), radius: 3.5, length: 90)
        }
        let t = cycle(0.1, 0)
        meteor(&context, head: p(w * (1.0 - 0.8 * t), h * (0.02 + 0.86 * t)), radius: max(14, h * 0.035), length: h * 0.55)

        // Embers.
        var embers = Path()
        for i in 0 ..< 50 {
            let x = dice.next() * w + sin(time + Double(i)) * 14
            let y = ground - cycle(dice.next(0.05 ... 0.12), dice.next()) * h * 0.8
            embers.addPath(circle(p(x, y), dice.next(1 ... 2.6)))
        }
        context.fill(embers, with: .color(rgb(0xFFC766, 0.85)))

        // Volcanoes.
        let rock = rgb(0x1C0405)
        for (fx, fw, fh) in [(0.36, 0.2, 0.24), (0.7, 0.24, 0.3)] {
            let x = w * fx, half = w * fw / 2, top = ground - h * fh
            glow(&context, p(x, top), half * 0.8, 0xFF6A1A, 0.8)
            context.fill(
                polygon([(x - half * 1.1, ground + 20), (x - half * 0.3, top + h * 0.06), (x - half * 0.16, top),
                         (x, top + 6), (x + half * 0.16, top), (x + half * 0.32, top + h * 0.07), (x + half * 1.1, ground + 20)]),
                with: .color(rgb(0x3A0A08)))
            context.stroke(
                line([(x - 4, top + 4), (x - half * 0.12, top + h * 0.08), (x - half * 0.06, top + h * 0.13), (x - half * 0.2, top + h * 0.2)]),
                with: .color(rgb(0xFF7A1F)), style: pen(4))
            context.stroke(
                line([(x + 6, top + 4), (x + half * 0.14, top + h * 0.07), (x + half * 0.12, top + h * 0.12)]),
                with: .color(rgb(0xFFB23F)), style: pen(3))
        }

        // Ground and dinosaurs.
        var land = Path()
        land.move(to: p(0, h))
        land.addLine(to: p(0, ground))
        land.addQuadCurve(to: p(w * 0.5, ground + 4), control: p(w * 0.25, ground - 14))
        land.addQuadCurve(to: p(w, ground - 4), control: p(w * 0.75, ground + 16))
        land.addLine(to: p(w, h))
        context.fill(land, with: .color(rock))
        let s = max(0.7, h / 600)
        sauropod(placed(context, at: p(w * 0.11, ground + 4), scale: s * 1.35), rock)
        var rex = placed(context, at: p(w * 0.9, ground + 4), scale: s * 1.3)
        rex.scaleBy(x: -1, y: 1)
        tyrannosaur(rex, rock)
        sauropod(placed(context, at: p(w * 0.52, ground + 10), scale: s * 0.8), rock)
    }

    private func meteor(_ context: inout GraphicsContext, head: CGPoint, radius r: CGFloat, length: CGFloat) {
        let angle = atan2(-0.55, 1.0)
        let dir = CGVector(dx: cos(angle), dy: sin(angle))
        let tail = p(head.x + dir.dx * length, head.y + dir.dy * length)
        let nx = -dir.dy, ny = dir.dx
        func trail(_ spread: CGFloat, _ reach: CGFloat) -> Path {
            let end = p(head.x + dir.dx * length * reach, head.y + dir.dy * length * reach)
            return polygon([
                (head.x + nx * r * spread, head.y + ny * r * spread), (end.x, end.y),
                (head.x - nx * r * spread, head.y - ny * r * spread),
            ])
        }
        context.fill(
            trail(1.5, 1),
            with: .linearGradient(Gradient(colors: [rgb(0xFF8A1F, 0.95), rgb(0xFF3B0F, 0)]), startPoint: head, endPoint: tail))
        context.fill(
            trail(0.9, 0.7),
            with: .linearGradient(Gradient(colors: [rgb(0xFFF6C2), rgb(0xFFB23F, 0)]), startPoint: head, endPoint: tail))
        glow(&context, head, r * 4, 0xFFB347, 0.8)
        context.fill(circle(head, r * 1.15), with: .color(rgb(0xFFD166)))
        context.fill(circle(head, r * 0.85), with: .color(rgb(0xFFF8DC)))
    }

    private func sauropod(_ context: GraphicsContext, _ color: Color) {
        var body = oval(0, -42, 38, 22)
        body.addPath(box(-28, -36, 11, 36, 3))
        body.addPath(box(-12, -34, 10, 34, 3))
        body.addPath(box(12, -34, 10, 34, 3))
        body.addPath(box(24, -36, 11, 36, 3))
        var neck = Path()
        neck.move(to: p(14, -58))
        neck.addQuadCurve(to: p(50, -112), control: p(44, -66))
        neck.addLine(to: p(60, -108))
        neck.addQuadCurve(to: p(32, -32), control: p(56, -56))
        neck.closeSubpath()
        var tail = Path()
        tail.move(to: p(-24, -56))
        tail.addQuadCurve(to: p(-100, -22), control: p(-60, -40))
        tail.addQuadCurve(to: p(-26, -28), control: p(-60, -26))
        tail.closeSubpath()
        for part in [body, neck, tail, oval(60, -112, 13, 8)] { context.fill(part, with: .color(color)) }
    }

    private func tyrannosaur(_ context: GraphicsContext, _ color: Color) {
        var body = Path()
        body.move(to: p(-95, -40))
        body.addQuadCurve(to: p(-10, -72), control: p(-50, -56))
        body.addQuadCurve(to: p(26, -96), control: p(16, -78))
        body.addLine(to: p(34, -110))
        body.addLine(to: p(70, -104))
        body.addLine(to: p(72, -92))
        body.addLine(to: p(46, -90))
        body.addLine(to: p(66, -80))
        body.addLine(to: p(40, -78))
        body.addQuadCurve(to: p(8, -40), control: p(36, -50))
        body.addQuadCurve(to: p(-95, -40), control: p(-40, -36))
        body.closeSubpath()
        context.fill(body, with: .color(color))
        context.fill(oval(-4, -48, 16, 18), with: .color(color))
        context.stroke(line([(-6, -44), (4, -22), (-4, -4), (12, -3)]), with: .color(color), style: pen(10))
        context.stroke(line([(8, -44), (20, -24), (18, -4), (32, -3)]), with: .color(color), style: pen(9))
        context.stroke(line([(26, -64), (38, -58), (42, -64)]), with: .color(color), style: pen(5))
    }

    // MARK: Flowers

    private func flowers(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        sky(&context, size, [(0x7FD36A, 0), (0x4DB848, 0.35), (0x2E9A3A, 0.7), (0x1C7A30, 1)])
        // Rolling bands of meadow.
        for (i, hex) in [UInt32(0x5CC24F), 0x3AA843, 0x268C36].enumerated() {
            let y = h * (0.18 + 0.26 * CGFloat(i))
            var band = Path()
            band.move(to: p(0, h))
            band.addLine(to: p(0, y))
            band.addCurve(to: p(w, y + 10), control1: p(w * 0.3, y + (i % 2 == 0 ? -70 : 70)), control2: p(w * 0.65, y + (i % 2 == 0 ? 70 : -70)))
            band.addLine(to: p(w, h))
            context.fill(band, with: .color(rgb(hex, 0.7)))
        }
        var dice = Dice(21)
        var grass = Path()
        for _ in 0 ..< 220 {
            let x = dice.next() * w, y = dice.next() * h
            let len = 6 + 16 * y / h
            grass.move(to: p(x, y))
            grass.addLine(to: p(x + 3, y - len))
            grass.move(to: p(x + 3, y))
            grass.addLine(to: p(x + 9, y - len * 0.8))
        }
        context.stroke(grass, with: .color(rgb(0x176B2A, 0.6)), style: pen(1.6))

        let colors: [UInt32] = [0xFF4F9A, 0xFFD60A, 0xFFFFFF, 0x9D4EDD, 0xFF7B00, 0x3A86FF, 0xEF233C, 0xFF9ECD]
        // Far flowers are small, near ones large; drawn in rows so near
        // ones overlap far ones.
        let rows = 14
        let scale = max(0.8, h / 650)
        for row in 0 ..< rows {
            let depth = CGFloat(row) / CGFloat(rows - 1)
            let count = Int(w / (40 + 36 * depth))
            var byColor = [Path](repeating: Path(), count: colors.count)
            var hearts = Path(), darkHearts = Path(), stems = Path()
            for i in 0 ..< count {
                let x = (CGFloat(i) + dice.next()) * w / CGFloat(max(count, 1))
                let y = (CGFloat(row) + dice.next()) * h / CGFloat(rows)
                let r = (5 + depth * depth * 15 + dice.next(0 ... 3)) * scale
                let c = Int(dice.next() * Double(colors.count)) % colors.count
                let turn = dice.next(0 ... 1)
                let sway = CGFloat(sin(time * 1.3 + Double(x) * 0.012)) * r * 0.22
                let center = p(x + sway, y)
                stems.move(to: center)
                stems.addQuadCurve(to: p(x, y + r * 2.4), control: p(x + sway * 0.3, y + r))
                for k in 0 ..< 5 {
                    let a = turn * 6.28 + Double(k) * 1.2566
                    byColor[c].addEllipse(
                        in: CGRect(x: center.x + cos(a) * r * 0.62 - r * 0.46, y: center.y + sin(a) * r * 0.62 - r * 0.46,
                                   width: r * 0.92, height: r * 0.92))
                }
                let heart = CGRect(x: center.x - r * 0.34, y: center.y - r * 0.34, width: r * 0.68, height: r * 0.68)
                if c == 1 || c == 4 { darkHearts.addEllipse(in: heart) } else { hearts.addEllipse(in: heart) }
            }
            context.stroke(stems, with: .color(rgb(0x145C24, 0.85)), style: pen(1 + depth * 2.2))
            for (c, path) in byColor.enumerated() { context.fill(path, with: .color(rgb(colors[c]))) }
            context.fill(hearts, with: .color(rgb(0xFFC300)))
            context.fill(darkHearts, with: .color(rgb(0x7A3E0C)))
        }
    }

    // MARK: Matrix

    private func matrix(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(rgb(0x000000)))
        let glyphs = AgentMindmapMatrixGlyphs.outlines
        guard !glyphs.isEmpty else { return }
        let cell = AgentMindmapMatrixGlyphs.cell
        let columns = Int(size.width / cell) + 1
        let rows = Int(size.height / cell) + 1
        // One path per brightness, so a frame is a handful of fills.
        let levels = 6
        var buckets = [Path](repeating: Path(), count: levels)
        var heads = Path()
        var dice = Dice(99)
        let tick = Int(time * 2)
        for column in 0 ..< columns {
            let speed = dice.next(5 ... 14)
            let length = Int(dice.next(10 ... 26))
            let span = Double(rows + length + Int(dice.next(0 ... 12)))
            let head = Int((time * speed + dice.next() * span).truncatingRemainder(dividingBy: span))
            let x = CGFloat(column) * cell + cell / 2
            for back in 0 ..< length {
                let row = head - back
                guard row >= 0, row < rows else { continue }
                var hash = (column &* 73_856_093) ^ (row &* 19_349_663)
                // A few cells change their glyph now and then.
                if hash % 7 == 0 { hash = hash &+ (tick &+ column) &* 31 }
                let glyph = glyphs[(hash & 0xFFFF) % glyphs.count]
                let at = CGAffineTransform(translationX: x, y: CGFloat(row) * cell + cell / 2)
                if back == 0 {
                    heads.addPath(glyph, transform: at)
                } else {
                    buckets[min(levels - 1, back * levels / length)].addPath(glyph, transform: at)
                }
            }
        }
        for (level, path) in buckets.enumerated() {
            context.fill(path, with: .color(rgb(0x00FF41, 1 - Double(level) * 0.15)))
        }
        context.fill(heads, with: .color(rgb(0xD8FFD8)))
    }

    // MARK: Snow

    private func snow(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        sky(&context, size, [(0x0A1A44, 0), (0x1D3F85, 0.55), (0x4A78C2, 1)])
        var dice = Dice(5)
        var twinkles = Path()
        for _ in 0 ..< 70 { twinkles.addPath(circle(p(dice.next() * w, dice.next(0 ... 0.6) * h), dice.next(0.6 ... 1.5))) }
        context.fill(twinkles, with: .color(rgb(0xFFFFFF, 0.7)))
        let moon = p(w * 0.9, h * 0.16)
        glow(&context, moon, 110, 0xFFF3C4, 0.35)
        context.fill(circle(moon, 38), with: .color(rgb(0xFFF6D8)))

        // Far hill, pines, near hill.
        var far = Path()
        far.move(to: p(0, h))
        far.addLine(to: p(0, h * 0.8))
        far.addCurve(to: p(w, h * 0.78), control1: p(w * 0.3, h * 0.68), control2: p(w * 0.6, h * 0.92))
        far.addLine(to: p(w, h))
        context.fill(far, with: .color(rgb(0xA9C4EE)))
        let s = max(0.7, h / 650)
        for (fx, k) in [(0.27, 0.8), (0.31, 1.1), (0.62, 0.7), (0.84, 1.0), (0.9, 1.5), (0.96, 1.1)] {
            pine(placed(context, at: p(w * fx, h * 0.9), scale: s * k))
        }
        var near = Path()
        near.move(to: p(0, h))
        near.addLine(to: p(0, h * 0.9))
        near.addQuadCurve(to: p(w * 0.5, h * 0.9), control: p(w * 0.25, h * 0.82))
        near.addQuadCurve(to: p(w, h * 0.87), control: p(w * 0.75, h * 0.97))
        near.addLine(to: p(w, h))
        context.fill(near, with: .color(rgb(0xF4F8FF)))

        flakes(&context, size, count: 110, radius: 1.2 ... 2.4, seed: 8)

        let spot = Self.santaFrame(in: size, avoiding: covered)
        var figure = placed(context, at: p(spot.midX, spot.maxY), scale: spot.height / 240)
        // Wave toward the middle of the map.
        if spot.midX > w / 2 { figure.scaleBy(x: -1, y: 1) }
        santa(figure)

        flakes(&context, size, count: 60, radius: 2.4 ... 4, seed: 13)
    }

    /// Where Santa stands: the place along the bottom that the map covers
    /// least, the left corner when several are equally clear.
    static func santaFrame(in size: CGSize, avoiding covered: [CGRect]) -> CGRect {
        let w = size.width, h = size.height
        let height = min(max(h * 0.42, 170), min(h * 0.7, 340))
        let width = height * 0.7
        let left = max(w * 0.11, width / 2 + 8)
        func frame(_ x: CGFloat) -> CGRect {
            CGRect(x: x - width / 2, y: h * 0.97 - height, width: width, height: height)
        }
        func hidden(_ rect: CGRect) -> CGFloat {
            covered.reduce(0) { sum, other in
                let overlap = rect.intersection(other)
                return overlap.isNull ? sum : sum + overlap.width * overlap.height
            }
        }
        var best = frame(left)
        var least = hidden(best)
        guard least > 0 else { return best }
        for x in [w - left, w / 2, w * 0.3, w * 0.7] {
            let candidate = frame(x)
            let amount = hidden(candidate)
            if amount < least - 1 {
                best = candidate
                least = amount
            }
        }
        return best
    }

    private func flakes(
        _ context: inout GraphicsContext, _ size: CGSize, count: Int, radius: ClosedRange<Double>, seed: UInt64
    ) {
        var dice = Dice(seed)
        var path = Path()
        for _ in 0 ..< count {
            let x0 = dice.next() * size.width
            let y = cycle(dice.next(0.05 ... 0.12), dice.next()) * (size.height + 20) - 10
            let x = x0 + sin(time * 0.8 + x0) * 14
            let r = dice.next(radius)
            path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        context.fill(path, with: .color(rgb(0xFFFFFF, 0.92)))
    }

    private func pine(_ context: GraphicsContext) {
        context.fill(box(-6, -20, 12, 30), with: .color(rgb(0x5A3A22)))
        for i in 0 ..< 3 {
            let y = CGFloat(-14 - i * 28), half = CGFloat(36 - i * 8)
            context.fill(polygon([(-half, y), (0, y - 50), (half, y)]), with: .color(rgb(0x1B6B4A)))
            context.fill(polygon([(-half * 0.45, y - 28), (0, y - 50), (half * 0.45, y - 28)]), with: .color(rgb(0xF4F8FF)))
        }
    }

    /// Santa, 240 units tall, feet at the origin.
    private func santa(_ context: GraphicsContext) {
        let red = rgb(0xD91E2A), darkRed = rgb(0xA8121D), white = rgb(0xFFFFFF)
        let black = rgb(0x1E1A1A), skin = rgb(0xF8C9A6), gold = rgb(0xF5C542)
        context.fill(oval(0, 0, 80, 9), with: .color(rgb(0x8FA8D0, 0.6)))

        // Boots and legs.
        for side: CGFloat in [-1, 1] {
            context.fill(box(side * 22 - 15, -60, 30, 40, 6), with: .color(darkRed))
            context.fill(box(side * 22 - 16, -26, 32, 26, 5), with: .color(black))
            context.fill(oval(side * 30, -7, 22, 9), with: .color(black))
            context.fill(box(side * 22 - 18, -30, 36, 9, 4), with: .color(white))
        }

        // Resting arm.
        context.stroke(line([(-36, -128), (-62, -92)]), with: .color(red), style: pen(26))
        context.fill(circle(p(-66, -82), 12), with: .color(black))
        context.stroke(line([(-70, -100), (-54, -88)]), with: .color(white), style: pen(11))

        // Waving arm.
        var arm = context
        arm.translateBy(x: 36, y: -128)
        arm.rotate(by: .radians(sin(time * 3) * 0.14))
        arm.stroke(line([(0, 0), (34, -14), (44, -46)]), with: .color(red), style: pen(26))
        arm.fill(circle(p(47, -62), 13), with: .color(black))
        arm.fill(circle(p(35, -60), 6), with: .color(black))
        arm.stroke(line([(33, -46), (55, -52)]), with: .color(white), style: pen(11))

        // Coat, trim and belt.
        var coat = Path()
        coat.move(to: p(-30, -146))
        coat.addCurve(to: p(-58, -52), control1: p(-56, -130), control2: p(-62, -90))
        coat.addQuadCurve(to: p(58, -52), control: p(0, -40))
        coat.addCurve(to: p(30, -146), control1: p(62, -90), control2: p(56, -130))
        coat.closeSubpath()
        context.fill(coat, with: .color(red))
        context.fill(box(-8, -140, 16, 90), with: .color(white))
        var hem = Path()
        hem.move(to: p(-54, -52))
        hem.addQuadCurve(to: p(54, -52), control: p(0, -40))
        context.stroke(hem, with: .color(white), style: pen(14))
        context.fill(box(-58, -92, 116, 17, 3), with: .color(black))
        context.stroke(box(-13, -94, 26, 21, 3), with: .color(gold), style: pen(5))

        // Head and beard.
        context.fill(circle(p(-31, -168), 7), with: .color(skin))
        context.fill(circle(p(31, -168), 7), with: .color(skin))
        context.fill(circle(p(0, -170), 32), with: .color(skin))
        for (x, y, r) in [(-30, -160, 12), (30, -160, 12), (-26, -146, 14), (26, -146, 14), (-16, -132, 16),
                          (16, -132, 16), (0, -124, 18), (0, -146, 24), (-8, -112, 11), (8, -112, 11)] as [(CGFloat, CGFloat, CGFloat)] {
            context.fill(circle(p(x, y), r), with: .color(white))
        }
        context.fill(oval(0, -170, 24, 15), with: .color(skin))
        context.fill(circle(p(-18, -166), 6), with: .color(rgb(0xF28B82, 0.7)))
        context.fill(circle(p(18, -166), 6), with: .color(rgb(0xF28B82, 0.7)))
        context.fill(circle(p(-11, -176), 3.6), with: .color(black))
        context.fill(circle(p(11, -176), 3.6), with: .color(black))
        context.stroke(line([(-17, -183), (-7, -185)]), with: .color(white), style: pen(4))
        context.stroke(line([(7, -185), (17, -183)]), with: .color(white), style: pen(4))
        var mouth = Path()
        mouth.move(to: p(-8, -151))
        mouth.addQuadCurve(to: p(8, -151), control: p(0, -138))
        mouth.closeSubpath()
        context.fill(mouth, with: .color(rgb(0x8E1B22)))
        for side: CGFloat in [-1, 1] {
            var moustache = Path()
            moustache.move(to: p(0, -162))
            moustache.addQuadCurve(to: p(side * 26, -154), control: p(side * 16, -166))
            moustache.addQuadCurve(to: p(0, -154), control: p(side * 12, -146))
            moustache.closeSubpath()
            context.fill(moustache, with: .color(white))
            context.stroke(moustache, with: .color(rgb(0xD5DCE8)), style: pen(1.5))
        }
        context.fill(circle(p(0, -166), 6.5), with: .color(rgb(0xEE8E7C)))

        // Hat.
        var hat = Path()
        hat.move(to: p(-32, -196))
        hat.addCurve(to: p(20, -240), control1: p(-30, -226), control2: p(-6, -244))
        hat.addQuadCurve(to: p(52, -206), control: p(46, -236))
        hat.addQuadCurve(to: p(28, -214), control: p(38, -216))
        hat.addLine(to: p(32, -196))
        hat.closeSubpath()
        context.fill(hat, with: .color(red))
        context.fill(circle(p(52, -202), 11), with: .color(white))
        context.fill(box(-38, -204, 76, 17, 8.5), with: .color(white))
    }

    // MARK: Reef

    private func reef(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        sky(&context, size, [(0x22C1DC, 0), (0x0B7FC4, 0.4), (0x0A4A9A, 0.8), (0x0A2F6B, 1)])
        var rays = Path()
        for i in 0 ..< 6 {
            let x = w * (0.05 + 0.18 * CGFloat(i))
            let drift = CGFloat(sin(time * 0.3 + Double(i))) * 20
            rays.addPath(polygon([(x, 0), (x + 46, 0), (x + 150 + drift, h), (x + 40 + drift, h)]))
        }
        context.fill(
            rays, with: .linearGradient(
                Gradient(colors: [rgb(0xD8FBFF, 0.28), rgb(0xD8FBFF, 0)]), startPoint: .zero, endPoint: p(0, h * 0.85)))

        var dice = Dice(33)
        var bubbles = Path()
        for _ in 0 ..< 45 {
            let x = dice.next() * w
            let y = h * (1 - cycle(dice.next(0.05 ... 0.12), dice.next()))
            bubbles.addPath(circle(p(x + sin(time + x) * 5, y), dice.next(2 ... 7)))
        }
        context.stroke(bubbles, with: .color(rgb(0xE6FCFF, 0.7)), style: pen(1.3))

        let fishColors: [UInt32] = [0xFF8C1A, 0xFF3D7F, 0xFFE14D, 0x6BF178, 0xC86BFF, 0xFF5A36]
        let s = max(0.75, h / 650)
        for i in 0 ..< 18 {
            let right = i % 2 == 0
            let t = cycle(dice.next(0.025 ... 0.06), dice.next())
            let x = w * (right ? t * 1.2 - 0.1 : 1.1 - t * 1.2)
            let y = dice.next(0.08 ... 0.75) * h + sin(time * 2 + Double(i)) * 7
            var layer = placed(context, at: p(x, y), scale: dice.next(0.7 ... 1.5) * s)
            if !right { layer.scaleBy(x: -1, y: 1) }
            fish(layer, color: fishColors[i % fishColors.count], striped: i % 3 == 0)
        }

        // Seaweed.
        var weed = Path()
        for i in 0 ..< 14 {
            let x = w * (CGFloat(i) + 0.3) / 14
            let top = h * dice.next(0.62 ... 0.78)
            let sway = CGFloat(sin(time * 1.1 + Double(i))) * 16
            weed.move(to: p(x, h))
            weed.addCurve(to: p(x + sway, top), control1: p(x - sway * 1.5, h - (h - top) * 0.35), control2: p(x + sway * 1.5, h - (h - top) * 0.65))
        }
        context.stroke(weed, with: .color(rgb(0x2FBF71)), style: pen(7 * s))

        var sand = Path()
        sand.move(to: p(0, h))
        sand.addLine(to: p(0, h * 0.92))
        sand.addCurve(to: p(w, h * 0.91), control1: p(w * 0.3, h * 0.86), control2: p(w * 0.7, h * 0.97))
        sand.addLine(to: p(w, h))
        context.fill(sand, with: .color(rgb(0xF2D49B)))

        let coral: [UInt32] = [0xFF4F8B, 0xFF8A3D, 0xB45CFF, 0xFFD23F, 0x2EE6B8, 0xF72585]
        let count = max(8, Int(w / 80))
        for i in 0 ..< count {
            let x = w * (CGFloat(i) + 0.5) / CGFloat(count)
            let base = h * (0.95 + 0.03 * CGFloat(i % 2))
            let tall = dice.next(60 ... 120) * s * (i < 3 || i > count - 4 ? 1.5 : 1)
            let color = rgb(coral[i % coral.count])
            switch i % 3 {
            case 0:
                var branch = line([(x, base), (x, base - tall)])
                for (k, side) in [(0.3, -1.0), (0.45, 1.0), (0.62, -1.0), (0.72, 1.0)] {
                    let y = base - tall * k, reach = tall * 0.3 * side
                    branch.move(to: p(x, y))
                    branch.addLine(to: p(x + reach, y - tall * 0.15))
                    branch.addLine(to: p(x + reach * 1.1, y - tall * 0.38))
                }
                context.stroke(branch, with: .color(color), style: pen(9 * s))
            case 1:
                let r = tall * 0.45
                context.fill(oval(x, base, r, r * 0.85), with: .color(color))
                var grooves = Path()
                for k in 1 ... 3 {
                    let g = r * CGFloat(k) / 4
                    grooves.move(to: p(x - g, base))
                    grooves.addQuadCurve(to: p(x + g, base), control: p(x, base - g * 1.7))
                }
                context.stroke(grooves, with: .color(rgb(0x000000, 0.18)), style: pen(2.5))
            default:
                for k in -2 ... 2 {
                    let tube = tall * (0.75 - 0.15 * CGFloat(abs(k)))
                    let tx = x + CGFloat(k) * 13 * s
                    context.fill(box(tx - 6 * s, base - tube, 12 * s, tube + 10, 5 * s), with: .color(color))
                    context.fill(oval(tx, base - tube + 3, 4.5 * s, 2.5 * s), with: .color(rgb(0x000000, 0.35)))
                }
            }
        }
    }

    private func fish(_ context: GraphicsContext, color: UInt32, striped: Bool) {
        let fill = rgb(color)
        context.fill(polygon([(-14, 0), (-32, -12), (-28, 0), (-32, 12)]), with: .color(fill))
        context.fill(polygon([(-8, -8), (2, -18), (10, -8)]), with: .color(fill))
        let body = oval(0, 0, 20, 12)
        context.fill(body, with: .color(fill))
        if striped {
            var inside = context
            inside.clip(to: body)
            inside.fill(box(-8, -14, 5, 28), with: .color(rgb(0xFFFFFF, 0.9)))
            inside.fill(box(3, -14, 4, 28), with: .color(rgb(0xFFFFFF, 0.9)))
        } else {
            context.fill(oval(-2, 6, 14, 4), with: .color(rgb(0xFFFFFF, 0.3)))
        }
        context.fill(circle(p(12, -3), 3.6), with: .color(rgb(0xFFFFFF)))
        context.fill(circle(p(13, -3), 2), with: .color(rgb(0x101010)))
    }

    // MARK: Stars

    private func stars(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(rgb(0x000000)))
        var dice = Dice(11)
        let levels = 6
        var buckets = [Path](repeating: Path(), count: levels)
        for i in 0 ..< 360 {
            let x = dice.next() * size.width, y = dice.next() * size.height
            let r = dice.next(0.6 ... 1.9)
            // A slow twinkle, each star on its own phase.
            let twinkle = 0.5 + 0.5 * sin(time * 1.3 + Double(i))
            buckets[min(levels - 1, Int(twinkle * Double(levels)))]
                .addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        for (level, path) in buckets.enumerated() {
            context.fill(path, with: .color(rgb(0xFFFFFF, 0.25 + 0.75 * Double(level) / Double(levels - 1))))
        }
    }
}
