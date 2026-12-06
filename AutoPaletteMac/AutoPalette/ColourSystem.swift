import Foundation

/// How a fixture mixes colour, so gel palettes can be calculated for it.
enum ColourSystem {
    case cmy(flags: [CMYSolver.V3])
    case emitters([Emitter])

    var label: String {
        switch self {
        case .cmy: return "CMY"
        case .emitters(let e): return e.map(\.shortName).joined()
        }
    }
}

struct Emitter {
    var param: String        // Eos parameter name
    var shortName: String    // R, G, B, W ...
    var X: Double, Y: Double, Z: Double   // light output at 100%
    var spectrum: [Double]? = nil   // 380-780 nm, 10 nm steps (Eos calibration only)
    var assumed: Bool        // true when the GDTF gave no colour and a typical LED colour was used
    var x: Double { let s = X + Y + Z; return s > 0 ? X / s : 0 }
    var y: Double { let s = X + Y + Z; return s > 0 ? Y / s : 0 }
}

enum ColourMatch: String, CaseIterable {
    case brightest, hybrid, spectral
    var title: String { rawValue.capitalized }
}

enum ColourSystems {
    /// GDTF attribute -> (Eos parameter, short name, typical colour used if the GDTF's own value is missing or invalid).
    static let known: [String: (String, String, XYY)] = [
        "ColorAdd_R": ("Red", "R", XYY(x: 0.690, y: 0.310, Y: 30)),
        "ColorAdd_G": ("Green", "G", XYY(x: 0.170, y: 0.700, Y: 65)),
        "ColorAdd_B": ("Blue", "B", XYY(x: 0.140, y: 0.050, Y: 8)),
        "ColorAdd_W": ("White", "W", XYY(x: 0.3127, y: 0.329, Y: 100)),
        "ColorAdd_WW": ("Warm White", "WW", XYY(x: 0.4476, y: 0.4074, Y: 90)),
        "ColorAdd_CW": ("Cool White", "CW", XYY(x: 0.290, y: 0.300, Y: 100)),
        "ColorAdd_A": ("Amber", "A", XYY(x: 0.570, y: 0.420, Y: 55)),
        "ColorAdd_RY": ("Amber", "A", XYY(x: 0.570, y: 0.420, Y: 55)),
        "ColorAdd_GY": ("Lime", "L", XYY(x: 0.400, y: 0.560, Y: 85)),
        "ColorAdd_C": ("Cyan", "C", XYY(x: 0.030, y: 0.400, Y: 45)),
        "ColorAdd_DR": ("Deep Red", "DR", XYY(x: 0.700, y: 0.295, Y: 6)),
        "ColorAdd_I": ("Indigo", "I", XYY(x: 0.154, y: 0.031, Y: 5)),
    ]
    static let order = ["ColorAdd_DR", "ColorAdd_R", "ColorAdd_RY", "ColorAdd_A", "ColorAdd_GY", "ColorAdd_G", "ColorAdd_C",
                        "ColorAdd_B", "ColorAdd_I", "ColorAdd_W", "ColorAdd_WW", "ColorAdd_CW"]

    /// Names an emitter might be listed under in the GDTF for each attribute.
    private static func emitterNames(_ attr: String, function: EmitterFunction, param: String) -> [String] {
        [function.emitter, function.name, param].compactMap { $0 }
    }

    /// A chromaticity is usable if it lies inside the CIE diagram (some GDTFs contain nonsense values).
    private static func valid(_ c: XYY) -> Bool { c.x > 0 && c.y > 0 && c.x < 0.85 && c.y < 0.85 && c.x + c.y <= 1 && c.Y > 0 }

    static func detect(_ fx: Fixture, mode modeName: String?) -> ColourSystem? {
        if let flags = PaletteGenerator.cmyFlags(fx, mode: modeName) { return .cmy(flags: flags) }
        guard let mode = fx.modes.first(where: { $0.name == modeName }) ?? fx.modes.first else { return nil }
        var out: [Emitter] = []
        for attr in order {
            guard let f = mode.emitterFunctions.first(where: { $0.attribute == attr }), let info = known[attr] else { continue }
            let names = emitterNames(attr, function: f, param: info.0)
            var c = names.compactMap { fx.emitters[$0] }.first
            var assumed = false
            if let m = c, !valid(m) {
                // Keep a plausible brightness from the file, but use a typical colour for the broken chromaticity.
                c = XYY(x: info.2.x, y: info.2.y, Y: (m.Y > 0 && m.Y <= 100) ? m.Y : info.2.Y); assumed = true
            } else if c == nil { c = info.2; assumed = true }
            let e = c!
            let Y = e.Y / 100
            out.append(Emitter(param: info.0, shortName: info.1, X: e.x * Y / e.y, Y: Y, Z: (1 - e.x - e.y) * Y / e.y, assumed: assumed))
        }
        return out.count >= 3 ? .emitters(out) : nil    // need at least three to make colours
    }
}

/// Additive (RGB, RGBW, RGBA ...) colour matching.
/// Finds emitter levels (0-1) whose mix has the gel's chromaticity at the highest output the fixture can reach.
/// This is a small linear programme: maximise s subject to  sum(level_i * emitter_i) = s * target,  0 <= level <= 1.
/// Its best solution always has every emitter at 0, at 1, or one of two "free" emitters, so we try each such combination.
enum AdditiveSolver {
    typealias V3 = SIMD3<Double>
    struct Result { var levels: [Double]; var deltaXY: Double }

    private static let white = (x: 0.3127, y: 0.329)

    private static func det(_ a: V3, _ b: V3, _ c: V3) -> Double { a.x * (b.y * c.z - b.z * c.y) - a.y * (b.x * c.z - b.z * c.x) + a.z * (b.x * c.y - b.y * c.x) }

    /// Best output scale and levels for target chromaticity, or nil if outside the fixture's gamut.
    private static func best(_ e: [V3], x: Double, y: Double) -> (s: Double, levels: [Double])? {
        let t = V3(x / y, 1, (1 - x - y) / y)
        let m = e.count
        var result: (Double, [Double])?
        for a in 0..<m {
            for b in (a + 1)..<m {
                let others = (0..<m).filter { $0 != a && $0 != b }
                for mask in 0..<(1 << others.count) {
                    var fixed = V3(0, 0, 0)
                    var lv = [Double](repeating: 0, count: m)
                    for (k, i) in others.enumerated() where mask & (1 << k) != 0 { fixed += e[i]; lv[i] = 1 }
                    // fa*e[a] + fb*e[b] - s*t = -fixed   (Cramer's rule)
                    let ea = e[a], eb = e[b], nt = -t, rhs = -fixed
                    let d = det(ea, eb, nt)
                    guard abs(d) > 1e-12 else { continue }
                    let fa = det(rhs, eb, nt) / d, fb = det(ea, rhs, nt) / d, s = det(ea, eb, rhs) / d
                    guard s > 1e-9, fa > -1e-9, fa < 1 + 1e-9, fb > -1e-9, fb < 1 + 1e-9 else { continue }
                    if result == nil || s > result!.0 {
                        lv[a] = min(max(fa, 0), 1); lv[b] = min(max(fb, 0), 1)
                        result = (s, lv)
                    }
                }
            }
        }
        return result
    }

    /// Eos's gel match modes: Brightest keeps the gel's chromaticity at the highest output; Spectral reproduces the gel's spectrum
    /// under a tungsten lamp; Hybrid is half way between the two.
    static func solve(gel: Gel, emitters: [Emitter], match: ColourMatch) -> Result {
        let base = solve(gel: gel, emitters: emitters)
        guard match != .brightest, let sp = spectral(gel: gel, emitters: emitters) else { return base }
        let levels = match == .spectral ? sp : zip(base.levels, sp).map { ($0 + $1) / 2 }
        var X = 0.0, Y = 0.0, Z = 0.0
        for (l, em) in zip(levels, emitters) { X += l * em.X; Y += l * em.Y; Z += l * em.Z }
        let sum = X + Y + Z
        return Result(levels: levels, deltaXY: sum > 0 ? hypot(X / sum - gel.x, Y / sum - gel.y) : base.deltaXY)
    }

    /// Whether the gel and every emitter have spectra, so Spectral and Hybrid mean something.
    static func canMatchSpectrally(gel: Gel, emitters: [Emitter]) -> Bool {
        gel.spectrum != nil && emitters.count > 3 && emitters.allSatisfy { $0.spectrum?.count == 41 }
    }

    /// Non-negative least squares fit of the gel's spectrum (times a 3200 K lamp) by the emitter spectra,
    /// scaled so the strongest emitter is at full.
    private static func spectral(gel: Gel, emitters: [Emitter]) -> [Double]? {
        guard canMatchSpectrally(gel: gel, emitters: emitters), let g = gel.spectrum, g.count == 41 else { return nil }
        let lamp: [Double] = (0..<41).map { i in
            let l = (380 + 10 * Double(i)) * 1e-9
            return 1 / (pow(l, 5) * (exp(1.4388e-2 / (l * 3200)) - 1))
        }
        let top = lamp.max() ?? 1
        let target = (0..<41).map { lamp[$0] / top * g[$0] }
        let S = emitters.map { $0.spectrum! }
        let n = S.count
        // Work on the normal equations: each sweep is n x n instead of n x 41 x n.
        var G = [[Double]](repeating: [Double](repeating: 0, count: n), count: n), bvec = [Double](repeating: 0, count: n)
        for i in 0..<n {
            for w in 0..<41 { bvec[i] += S[i][w] * target[w] }
            for k in i..<n { var d = 0.0; for w in 0..<41 { d += S[i][w] * S[k][w] }; G[i][k] = d; G[k][i] = d }
        }
        var u = [Double](repeating: 0, count: n)
        for _ in 0..<2000 {
            var moved = 0.0
            for i in 0..<n where G[i][i] > 0 {
                var r = bvec[i]
                for k in 0..<n where k != i { r -= G[i][k] * u[k] }
                let v = max(0, r / G[i][i])
                moved = max(moved, abs(v - u[i])); u[i] = v
            }
            if moved < 1e-10 { break }
        }
        guard let mx = u.max(), mx > 0 else { return nil }
        return u.map { $0 / mx }
    }

    static func solve(gel: Gel, emitters: [Emitter]) -> Result {
        let e = emitters.map { V3($0.X, $0.Y, $0.Z) }
        if let r = best(e, x: gel.x, y: gel.y) { return Result(levels: r.levels, deltaXY: 0) }
        // Outside the gamut: the nearest colour the fixture can make, found on the edge of the polygon its emitters span.
        let pts = e.compactMap { v -> (Double, Double)? in let s = v.x + v.y + v.z; return s > 1e-12 && v.y > 0 ? (v.x / s, v.y / s) : nil }
        let hull = Self.hull(pts)
        guard hull.count >= 2 else { return Result(levels: [Double](repeating: 0, count: e.count), deltaXY: 0) }
        var near = hull[0], bestD = Double.infinity
        for i in hull.indices {
            let p = hull[i], q = hull[(i + 1) % hull.count]
            let dx = q.0 - p.0, dy = q.1 - p.1, l2 = dx * dx + dy * dy
            let u = l2 > 0 ? min(max(((gel.x - p.0) * dx + (gel.y - p.1) * dy) / l2, 0), 1) : 0
            let c = (p.0 + u * dx, p.1 + u * dy), d = hypot(c.0 - gel.x, c.1 - gel.y)
            if d < bestD { bestD = d; near = c }
        }
        let cx = hull.map(\.0).reduce(0, +) / Double(hull.count), cy = hull.map(\.1).reduce(0, +) / Double(hull.count)
        // Step in from the edge until the exact solver accepts the point.
        var k = 0.0
        for _ in 0..<40 {
            let x = near.0 + (cx - near.0) * k, y = near.1 + (cy - near.1) * k
            if let r = best(e, x: x, y: y) { return Result(levels: r.levels, deltaXY: hypot(x - gel.x, y - gel.y)) }
            k = k == 0 ? 1e-7 : k * 2
        }
        return Result(levels: [Double](repeating: 0, count: e.count), deltaXY: bestD)
    }

    /// Convex hull of xy points (counter-clockwise).
    private static func hull(_ p: [(Double, Double)]) -> [(Double, Double)] {
        let s = p.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        guard s.count > 2 else { return s }
        func cross(_ o: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double { (a.0 - o.0) * (b.1 - o.1) - (a.1 - o.1) * (b.0 - o.0) }
        var lo: [(Double, Double)] = [], up: [(Double, Double)] = []
        for q in s { while lo.count >= 2, cross(lo[lo.count - 2], lo[lo.count - 1], q) <= 0 { lo.removeLast() }; lo.append(q) }
        for q in s.reversed() { while up.count >= 2, cross(up[up.count - 2], up[up.count - 1], q) <= 0 { up.removeLast() }; up.append(q) }
        return Array(lo.dropLast()) + Array(up.dropLast())
    }
}
