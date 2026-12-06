import Foundation

/// Works out Cyan / Magenta / Yellow flag positions that make a fixture's CMY system look like a gel.
///
/// Model: each flag is a filter whose RGB transmittance at 100% is known (GDTF <Filter> colour relative to the
/// open beam). Inserting a flag by fraction f scales its density, so T = Π Tflag^f (Beer–Lambert).
/// The gel is described by its measured tungsten colour. We search the 3 flag positions for the closest
/// match in hue and saturation (brightness matters less), preferring less flag where several would do.
enum CMYSolver {
    struct Result { var c: Double; var m: Double; var y: Double; var deltaXY: Double }

    typealias V3 = SIMD3<Double>

    private static func xyz(_ c: XYY) -> V3 {
        let Y = c.Y / 100
        guard c.y > 0 else { return V3(0, 0, 0) }
        return V3(c.x * Y / c.y, Y, (1 - c.x - c.y) * Y / c.y)
    }
    private static func linearRGB(_ v: V3) -> V3 {
        V3(3.2406 * v.x - 1.5372 * v.y - 0.4986 * v.z,
           -0.9689 * v.x + 1.8758 * v.y + 0.0415 * v.z,
           0.0557 * v.x - 0.2040 * v.y + 1.0570 * v.z)
    }
    private static func clampT(_ v: V3) -> V3 { V3(min(max(v.x, 0.003), 1), min(max(v.y, 0.003), 1), min(max(v.z, 0.003), 1)) }

    private static let tungsten = XYY(x: 0.4476, y: 0.4074, Y: 100)

    /// RGB transmittance of a measured colour relative to its source white.
    private static func transmittance(_ c: XYY, white: XYY) -> V3 {
        clampT(linearRGB(xyz(c)) / linearRGB(xyz(white)))
    }

    /// Flags from the fixture's own filter data. `open` is the colour of the open beam.
    static func flags(cyan: XYY, magenta: XYY, yellow: XYY, open: XYY) -> [V3] {
        [cyan, magenta, yellow].map { transmittance($0, white: open) }
    }

    static func solve(gel: Gel, flags: [V3]) -> Result {
        let target = transmittance(XYY(x: gel.x, y: gel.y, Y: gel.Y), white: tungsten)
        let logF = flags.map { V3(log($0.x), log($0.y), log($0.z)) }

        func total(_ c: Double, _ m: Double, _ y: Double) -> V3 {
            let l = logF[0] * c + logF[1] * m + logF[2] * y
            return V3(exp(l.x), exp(l.y), exp(l.z))
        }
        func chroma(_ t: V3) -> V3 { t / (t.x + t.y + t.z) }
        func lum(_ t: V3) -> Double { 0.2126 * t.x + 0.7152 * t.y + 0.0722 * t.z }
        let tc = chroma(target), tl = log(lum(target))

        func cost(_ c: Double, _ m: Double, _ y: Double) -> Double {
            let t = total(c, m, y)
            let d = chroma(t) - tc
            let dl = log(lum(t)) - tl
            return 100 * (d.x * d.x + d.y * d.y + d.z * d.z) + 0.05 * dl * dl + 0.002 * (c + m + y)
        }

        var best = (c: 0.0, m: 0.0, y: 0.0), bestCost = Double.infinity
        func scan(_ lo: V3, _ hi: V3, _ step: Double) {
            var c = lo.x
            while c <= hi.x + 1e-9 {
                var m = lo.y
                while m <= hi.y + 1e-9 {
                    var y = lo.z
                    while y <= hi.z + 1e-9 {
                        let k = cost(c, m, y)
                        if k < bestCost { bestCost = k; best = (c, m, y) }
                        y += step
                    }
                    m += step
                }
                c += step
            }
        }
        scan(V3(0, 0, 0), V3(1, 1, 1), 0.05)
        let b = best
        scan(V3(max(b.c - 0.05, 0), max(b.m - 0.05, 0), max(b.y - 0.05, 0)),
             V3(min(b.c + 0.05, 1), min(b.m + 0.05, 1), min(b.y + 0.05, 1)), 0.01)

        // How far is the achieved colour from the gel, in CIE xy?
        let whiteRGB = linearRGB(xyz(tungsten))
        let got = total(best.c, best.m, best.y) * whiteRGB
        let X = 0.4124 * got.x + 0.3576 * got.y + 0.1805 * got.z
        let Y = 0.2126 * got.x + 0.7152 * got.y + 0.0722 * got.z
        let Z = 0.0193 * got.x + 0.1192 * got.y + 0.9505 * got.z
        let s = X + Y + Z
        let dxy = s > 0 ? hypot(X / s - gel.x, Y / s - gel.y) : 1
        return Result(c: best.c, m: best.m, y: best.y, deltaXY: dxy)
    }
}
