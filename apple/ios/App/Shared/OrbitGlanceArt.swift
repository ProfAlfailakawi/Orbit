import SwiftUI

// MARK: - Orbit's night sky, drawn
//
// Each program is a body on a tilted orbit around one small lit world. A program that stopped has left its orbit: it drifts
// outside on a broken trail and carries a cross. A slow one is a hollow ring. The shapes say it without colour.

/// The page's own tokens, night and day; `plain` is the tinted/clear Home Screen, where only white and shape remain.
struct OrbitInk: Equatable {
    var light: Bool
    var plain: Bool = false

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    var ink: Color { plain ? .white : light ? Self.hex(0x10162F) : OrbitPalette.ink }
    var muted: Color { plain ? .white.opacity(0.75) : light ? Self.hex(0x475069) : OrbitPalette.muted }
    var accent: Color { plain ? .white : light ? Self.hex(0x3F46E0) : Self.hex(0x93A4FF) }
    var field: [Color] { light ? [Self.hex(0xFFFFFF), Self.hex(0xE7E9F8)] : [OrbitPalette.card, OrbitPalette.ground] }
    func tone(_ t: String) -> Color {
        if plain { return .white }
        switch t {
        case "bad": return light ? Self.hex(0xA3200F) : OrbitPalette.bad
        case "warn": return light ? Self.hex(0x7A4300) : OrbitPalette.warn
        case "ok": return light ? Self.hex(0x046A41) : OrbitPalette.ok
        default: return muted
        }
    }
}

/// The widget's background: a few fixed stars, never random (a widget is drawn again and again).
struct OrbitSky: View {
    let ink: OrbitInk
    var body: some View {
        ZStack {
            LinearGradient(colors: ink.field, startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { g, size in
                for i in 0..<34 {
                    let x = Double((i * 73 + 19) % 101) / 101 * size.width
                    let y = Double((i * 47 + 31) % 97) / 97 * size.height
                    let r = i % 7 == 0 ? 1.3 : 0.7
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(ink.accent.opacity(i % 7 == 0 ? 0.45 : 0.22)))
                }
            }
        }
    }
}

private func orbitPoint(_ c: CGPoint, _ rx: Double, _ ry: Double, _ angle: Double, _ tilt: Double) -> CGPoint {
    let x = rx * cos(angle), y = ry * sin(angle)
    return CGPoint(x: c.x + x * cos(tilt) - y * sin(tilt), y: c.y + x * sin(tilt) + y * cos(tilt))
}

private func orbitPath(_ c: CGPoint, _ rx: Double, _ ry: Double, _ tilt: Double, from: Double = 0, to: Double = 2 * .pi) -> Path {
    var p = Path()
    for i in 0...60 {
        let q = orbitPoint(c, rx, ry, from + (to - from) * Double(i) / 60, tilt)
        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    return p
}

/// The fleet in orbit. `tones` come worst first; an empty list draws the quiet, empty sky.
struct OrbitSystemArt: View {
    let tones: [String]
    let overall: String
    let ink: OrbitInk

    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let unit = min(size.width / 2, size.height / 2 * 1.45)
            let tilt = -0.30
            let rings: [Double] = [0.46, 0.64, 0.80]
            for r in rings { g.stroke(orbitPath(c, unit * r, unit * r * 0.55, tilt), with: .color(ink.muted.opacity(0.28)), lineWidth: 0.8) }

            // The world in the middle: lit from one side, in the colour of the whole reading.
            let core = unit * 0.20
            let disc = Path(ellipseIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2))
            if ink.plain {
                g.stroke(disc, with: .color(.white), lineWidth: 1.5)
            } else {
                g.fill(disc, with: .radialGradient(Gradient(colors: [ink.tone(overall), ink.tone(overall).opacity(0.18)]),
                                                   center: CGPoint(x: c.x - core * 0.45, y: c.y - core * 0.45), startRadius: 0, endRadius: core * 1.9))
            }
            g.stroke(orbitPath(c, core * 1.7, core * 0.45, tilt, from: -0.2, to: .pi + 0.2), with: .color(ink.tone(overall).opacity(0.85)), lineWidth: 1.4)

            let dot = max(2.6, unit * (tones.count > 14 ? 0.040 : 0.055))
            for (i, tone) in tones.prefix(24).enumerated() {
                let ring = rings[i % rings.count]
                // The golden angle keeps any number of bodies apart, and each in the same place every time.
                let angle = 0.6 + Double(i) * 2.39996
                let home = orbitPoint(c, unit * ring, unit * ring * 0.55, angle, tilt)
                if tone == "bad" {
                    let out = orbitPoint(c, unit * 0.96, unit * 0.96 * 0.64, angle + 0.22, tilt)
                    var trail = Path(); trail.move(to: home); trail.addLine(to: out)
                    g.stroke(trail, with: .color(ink.tone("bad").opacity(0.8)), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2.5]))
                    g.stroke(Path(ellipseIn: CGRect(x: home.x - dot * 0.7, y: home.y - dot * 0.7, width: dot * 1.4, height: dot * 1.4)),
                             with: .color(ink.tone("bad").opacity(0.7)), style: StrokeStyle(lineWidth: 0.9, dash: [1.5, 1.5]))
                    let s = dot * 1.9
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: out.x, y: out.y - s)); diamond.addLine(to: CGPoint(x: out.x + s, y: out.y))
                    diamond.addLine(to: CGPoint(x: out.x, y: out.y + s)); diamond.addLine(to: CGPoint(x: out.x - s, y: out.y)); diamond.closeSubpath()
                    g.fill(diamond, with: .color(ink.tone("bad")))
                    var cross = Path(); let k = s * 0.34
                    cross.move(to: CGPoint(x: out.x - k, y: out.y - k)); cross.addLine(to: CGPoint(x: out.x + k, y: out.y + k))
                    cross.move(to: CGPoint(x: out.x + k, y: out.y - k)); cross.addLine(to: CGPoint(x: out.x - k, y: out.y + k))
                    g.stroke(cross, with: .color(ink.plain ? .black : ink.light ? .white : OrbitPalette.ground), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                    continue
                }
                let box = CGRect(x: home.x - dot, y: home.y - dot, width: dot * 2, height: dot * 2)
                switch tone {
                case "warn":
                    g.stroke(Path(ellipseIn: box), with: .color(ink.tone("warn")), lineWidth: 1.8)
                case "ok":
                    // A short tail: it is moving.
                    g.stroke(orbitPath(c, unit * ring, unit * ring * 0.55, tilt, from: angle - 0.45, to: angle), with: .color(ink.tone("ok").opacity(0.55)), style: StrokeStyle(lineWidth: dot * 0.8, lineCap: .round))
                    g.fill(Path(ellipseIn: box), with: .color(ink.tone("ok")))
                default:
                    g.stroke(Path(ellipseIn: box.insetBy(dx: dot * 0.35, dy: dot * 0.35)), with: .color(ink.muted.opacity(0.8)), lineWidth: 0.9)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The day as a flight path, oldest first (mirrored for Arabic): a dot for an hour that was checked, a raised diamond for an
/// outage, and nothing at all for an hour nobody looked at.
struct OrbitDayTrack: View {
    let day: [OrbitHour]
    let ink: OrbitInk
    let rightToLeft: Bool

    var body: some View {
        Canvas { g, size in
            let step = size.width / Double(max(1, day.count))
            let base = size.height * 0.68
            for (i, hour) in day.enumerated() {
                let x = rightToLeft ? size.width - step * (Double(i) + 0.5) : step * (Double(i) + 0.5)
                let r = min(step * 0.34, 3.6)
                switch hour {
                case .unknown:
                    g.fill(Path(CGRect(x: x - 0.5, y: base - 1.5, width: 1, height: 3)), with: .color(ink.muted.opacity(0.45)))
                case .clear:
                    var line = Path(); line.move(to: CGPoint(x: x - step / 2, y: base)); line.addLine(to: CGPoint(x: x + step / 2, y: base))
                    g.stroke(line, with: .color(ink.tone("ok").opacity(0.45)), lineWidth: 1)
                    g.fill(Path(ellipseIn: CGRect(x: x - r, y: base - r, width: r * 2, height: r * 2)), with: .color(ink.tone("ok")))
                case .down:
                    let top = size.height * 0.22, s = min(step * 0.55, 5.5)
                    var stem = Path(); stem.move(to: CGPoint(x: x, y: base)); stem.addLine(to: CGPoint(x: x, y: top))
                    g.stroke(stem, with: .color(ink.tone("bad").opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    var d = Path()
                    d.move(to: CGPoint(x: x, y: top - s)); d.addLine(to: CGPoint(x: x + s, y: top))
                    d.addLine(to: CGPoint(x: x, y: top + s)); d.addLine(to: CGPoint(x: x - s, y: top)); d.closeSubpath()
                    g.fill(d, with: .color(ink.tone("bad")))
                }
            }
        }
    }
}

/// The same day round a dial, for the small size: twelve o'clock is now, the hours run back against the clock.
struct OrbitDayDial: View {
    let day: [OrbitHour]
    let ink: OrbitInk

    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 7
            g.stroke(Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)), with: .color(ink.muted.opacity(0.18)), lineWidth: 0.8)
            for (i, hour) in day.enumerated() {
                let a = -Double.pi / 2 - Double(day.count - 1 - i) / Double(day.count) * 2 * .pi
                func at(_ r: Double) -> CGPoint { CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }
                func circle(_ p: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
                switch hour {
                case .unknown: g.fill(circle(at(radius), 0.9), with: .color(ink.muted.opacity(0.55)))
                case .clear: g.fill(circle(at(radius), 3), with: .color(ink.tone("ok")))
                case .down:
                    let p = at(radius + 2), s = 5.0
                    var d = Path()
                    d.move(to: CGPoint(x: p.x, y: p.y - s)); d.addLine(to: CGPoint(x: p.x + s, y: p.y))
                    d.addLine(to: CGPoint(x: p.x, y: p.y + s)); d.addLine(to: CGPoint(x: p.x - s, y: p.y)); d.closeSubpath()
                    g.fill(d, with: .color(ink.tone("bad")))
                }
            }
            // «now»
            var tick = Path(); tick.move(to: CGPoint(x: c.x, y: c.y - radius + 6)); tick.addLine(to: CGPoint(x: c.x, y: c.y - radius + 11))
            g.stroke(tick, with: .color(ink.accent), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }
}
