import SwiftUI

enum Align { case left, center, right }

/// The subset of Scriptable's DrawContext the script uses, in its design coordinates.
struct Pen {
    var ctx: GraphicsContext
    let t: Theme

    func dot(_ x: Double, _ y: Double, _ w: Double, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: w)), with: .color(color))
    }

    func rounded(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ color: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
    }

    func screen(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) {
        let path = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        ctx.fill(path, with: .color(t.screen))
        ctx.stroke(path, with: .color(t.screenEdge), lineWidth: 1.5)
    }

    @discardableResult
    func text(_ string: String, _ x: Double, _ y: Double, _ step: Double, _ ratio: Double, _ color: Color,
              align: Align = .left, maxWidth: Double = 9999) -> Double {
        let shown = DotFont.fit(string, step: step, maxWidth: maxWidth)
        let w = DotFont.width(shown, step: step)
        var cx = align == .left ? x : align == .right ? x - w : x - w / 2
        let size = step * ratio
        let off = (step - size) / 2
        var path = Path()
        for ch in shown {
            let g = DotFont.glyph(ch)
            for (r, row) in g.rows.enumerated() {
                for (c, bit) in row.enumerated() where bit == "1" {
                    path.addEllipse(in: CGRect(x: cx + Double(c) * step + off, y: y + Double(r) * step + off, width: size, height: size))
                }
            }
            cx += Double(g.width + 1) * step
        }
        ctx.fill(path, with: .color(color))
        return w
    }

    func waveform(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ history: [Int], activeRatio: Double,
                  groups: Int, rows: Int, color: Color) {
        let groupW = w / Double(groups)
        let colStep = (groupW - groupW * 0.14) / 2
        let rowStep = h / Double(rows)
        let size = min(colStep, rowStep) * 0.68
        let samples = Array(history.suffix(groups))
        let maxV = max(samples.max() ?? 100, 100)
        let active = Int((Double(groups) * max(0.12, min(1, activeRatio))).rounded())

        for g in 0..<groups {
            let idx = g - (groups - samples.count)
            var lit = 2
            var failed = false
            if idx >= 0 {
                let v = samples[idx]
                if v <= 0 { lit = rows; failed = true }
                else { lit = max(2, min(rows, Int((1.5 + Double(v) / Double(maxV) * (Double(rows) - 1.5)).rounded()))) }
            }
            let gx = x + Double(g) * groupW
            for r in 0..<min(lit, rows) {
                let cy = y + Double(rows - 1 - r) * rowStep + (rowStep - size) / 2
                let c = failed ? t.bad : g < active ? color : t.dim
                dot(gx, cy, size, c)
                dot(gx + colStep * 0.85, cy, size, c)
            }
        }
    }

    func dottedBar(_ x: Double, _ y: Double, _ w: Double, ratio: Double, color: Color) {
        let step = 4.6, size = 2.5
        let count = Int(w / step)
        let split = Int((Double(count) * max(0.05, min(1, ratio))).rounded())
        for i in 0..<count { dot(x + Double(i) * step, y, size, i < split ? color : t.unlit) }
        let tx = x + Double(min(count - 1, split)) * step
        for k in -1...1 { dot(tx, y + Double(k) * 3.1, size, t.fg) }
    }

    func vertDots(_ x: Double, _ y1: Double, _ y2: Double) {
        for y in stride(from: y1, to: y2, by: 6) { dot(x, y, 2, t.unlit) }
    }

    func button(_ cx: Double, _ cy: Double, _ r: Double, fill: Color, edge: Color? = nil, width: Double = 1.6) {
        let path = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        ctx.fill(path, with: .color(fill))
        if let edge { ctx.stroke(path, with: .color(edge), lineWidth: width) }
    }

    func shield(_ cx: Double, _ cy: Double, _ s: Double, _ color: Color, filled: Bool) {
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - s * 0.52))
        for (dx, dy) in [(0.44, -0.34), (0.38, 0.14), (0.0, 0.54), (-0.38, 0.14), (-0.44, -0.34)] {
            p.addLine(to: CGPoint(x: cx + s * dx, y: cy + s * dy))
        }
        p.closeSubpath()
        if filled { ctx.fill(p, with: .color(color)) } else { ctx.stroke(p, with: .color(color), lineWidth: 2.6) }
    }

    func signal(_ cx: Double, _ cy: Double, _ s: Double, _ color: Color, cellular: Bool) {
        if cellular {
            for i in 0..<3 {
                let h = s * (0.28 + Double(i) * 0.24)
                rounded(cx - s * 0.4 + Double(i) * s * 0.32, cy + s * 0.38 - h, s * 0.2, h, 1.5, color)
            }
            return
        }
        for radius in [0.52, 0.31] {
            var p = Path()
            p.addArc(center: CGPoint(x: cx, y: cy + s * 0.3), radius: s * radius,
                     startAngle: .degrees(-138), endAngle: .degrees(-42), clockwise: false)
            ctx.stroke(p, with: .color(color), lineWidth: 2.5)
        }
        dot(cx - s * 0.1, cy + s * 0.2, s * 0.2, color)
    }

    func pauseBars(_ cx: Double, _ cy: Double, _ h: Double, _ color: Color) {
        let w = h * 0.24, gap = h * 0.2
        rounded(cx - gap / 2 - w, cy - h / 2, w, h, w * 0.35, color)
        rounded(cx + gap / 2, cy - h / 2, w, h, w * 0.35, color)
    }
}
