import Foundation

/// What the Eos library knows about wheels: which colours or gobos sit in each slot, with their names, colours and pictures.
/// Built from release_whl.idx, release_gel.idx and release_gob.idx/.dat when the library zip is read.
enum EosWheelLibrary {
    struct Wheel { var name: String; var contents: [String] }
    struct Gel { var name: String; var r: Double; var g: Double; var b: Double }
    struct Gobo { var name: String; var offset: Int?; var length: Int?; var same: String? }

    static var dataURL: URL { EosFixtureLibrary.dir.appendingPathComponent("EosWheelData.json") }
    static var picturesURL: URL { EosFixtureLibrary.dir.appendingPathComponent("EosGobos.dat") }

    private static var cache: (wheels: [String: Wheel], gels: [String: Gel], gobos: [String: Gobo])?
    private static func data() -> (wheels: [String: Wheel], gels: [String: Gel], gobos: [String: Gobo]) {
        if let c = cache { return c }
        var wheels: [String: Wheel] = [:], gels: [String: Gel] = [:], gobos: [String: Gobo] = [:]
        if let d = try? Data(contentsOf: dataURL), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in (j["wheels"] as? [String: [Any]]) ?? [:] {
                if v.count == 2, let n = v[0] as? String, let c = v[1] as? [String] { wheels[k] = Wheel(name: n, contents: c) }
            }
            for (k, v) in (j["gels"] as? [String: [Any]]) ?? [:] {
                if v.count == 4, let n = v[0] as? String, let r = (v[1] as? NSNumber)?.doubleValue, let g = (v[2] as? NSNumber)?.doubleValue, let b = (v[3] as? NSNumber)?.doubleValue {
                    gels[k] = Gel(name: n, r: r, g: g, b: b)
                }
            }
            for (k, v) in (j["gobos"] as? [String: [Any]]) ?? [:] {
                if v.count == 4, let n = v[0] as? String {
                    gobos[k] = Gobo(name: n, offset: (v[1] as? NSNumber)?.intValue, length: (v[2] as? NSNumber)?.intValue, same: v[3] as? String)
                }
            }
        }
        cache = (wheels, gels, gobos)
        return cache!
    }
    static func reset() { cache = nil }
    static var wheels: [String: Wheel] { data().wheels }
    static var gels: [String: Gel] { data().gels }
    static var gobos: [String: Gobo] { data().gobos }

    /// The picture (JPEG bytes) for a gobo or effect image, following "same as" links to the record that holds the data.
    static func picture(_ dcid: String) -> Data? {
        var cur = dcid, hops = 0
        let g = gobos
        while let r = g[cur], hops < 6 {
            if let o = r.offset, let l = r.length, l > 0, let h = try? FileHandle(forReadingFrom: picturesURL) {
                defer { try? h.close() }
                try? h.seek(toOffset: UInt64(o))
                return try? h.read(upToCount: l)
            }
            guard let s = r.same else { return nil }
            cur = s; hops += 1
        }
        return nil
    }

    /// Compact JSON for the three index files.
    static func build(wheels whl: [String: Any], gels gel: [String: Any], gobos gob: [String: Any], gelData: Data? = nil, cie: Data? = nil) -> Data? {
        // The index holds a washed-out display colour for each gel; the transmission spectrum gives the colour Eos shows.
        var xb: [Double] = [], yb: [Double] = [], zb: [Double] = []
        if let cie, cie.count >= 32 + 1203 * 8 {
            let t: [Double] = cie.withUnsafeBytes { r in (0..<1203).map { r.loadUnaligned(fromByteOffset: 32 + $0 * 8, as: Double.self) } }
            xb = Array(t[0..<401]); yb = Array(t[401..<802]); zb = Array(t[802..<1203])
        }
        func colour(_ x: [String: Any]) -> [Any] {
            let fallback: [Any] = [x["red"] ?? 0, x["green"] ?? 0, x["blue"] ?? 0]
            guard let gd = gelData, !xb.isEmpty, let o = (x["data_offset"] as? NSNumber)?.intValue, (x["data_len"] as? NSNumber)?.intValue == 808, o >= 0, o + 808 <= gd.count else { return fallback }
            var X = 0.0, Y = 0.0, Z = 0.0, Yw = 0.0
            gd.withUnsafeBytes { r in
                for i in 0..<101 {
                    let w = min(i * 4, 400), tr = r.loadUnaligned(fromByteOffset: o + i * 8, as: Double.self)
                    X += tr * xb[w]; Y += tr * yb[w]; Z += tr * zb[w]; Yw += yb[w]
                }
            }
            guard Yw > 0 else { return fallback }
            X /= Yw; Y /= Yw; Z /= Yw
            let lin = [3.2406 * X - 1.5372 * Y - 0.4986 * Z, -0.9689 * X + 1.8758 * Y + 0.0415 * Z, 0.0557 * X - 0.2040 * Y + 1.0570 * Z].map { max($0, 0) }
            let mx = lin.max() ?? 0
            guard mx > 0 else { return fallback }
            return lin.map { c -> Any in let v = c / mx; return Int(((v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255).rounded()) }
        }
        var w: [String: [Any]] = [:], g: [String: [Any]] = [:], o: [String: [Any]] = [:]
        for x in (whl["wheels"] as? [[String: Any]]) ?? [] {
            if let d = x["dcid"] as? String, let c = x["contents"] as? [String] { w[d.uppercased()] = [x["name"] as? String ?? "", c.map { $0.uppercased() }] }
        }
        for x in (gel["colors"] as? [[String: Any]]) ?? [] {
            if let d = x["dcid"] as? String { g[d.uppercased()] = [x["name"] as? String ?? ""] + colour(x) }
        }
        for x in (gob["images"] as? [[String: Any]]) ?? [] {
            if let d = x["dcid"] as? String { o[d.uppercased()] = [x["name"] as? String ?? "", x["data_offset"] ?? NSNull(), x["data_len"] ?? NSNull(), (x["same_as"] as? String)?.uppercased() ?? NSNull()] }
        }
        return try? JSONSerialization.data(withJSONObject: ["wheels": w, "gels": g, "gobos": o])
    }
}


/// Official Eos parameter names from the library (release_par.idx).
enum EosParameterNames {
    static var url: URL { EosFixtureLibrary.dir.appendingPathComponent("EosParameters.json") }
    private static var cache: [Int: String]?
    static var table: [Int: String] {
        if let c = cache { return c }
        var out: [Int: String] = [:]
        if let d = try? Data(contentsOf: url), let raw = try? JSONDecoder().decode([String: String].self, from: d) {
            for (k, v) in raw { if let i = Int(k) { out[i] = v } }
        }
        cache = out
        return out
    }
    static func reset() { cache = nil }
    static func build(_ par: [String: Any]) -> Data? {
        var out: [String: String] = [:]
        for x in (par["parameters"] as? [[String: Any]]) ?? [] { if let i = x["id"] as? Int, let n = x["name"] as? String { out[String(i)] = n } }
        return out.isEmpty ? nil : try? JSONEncoder().encode(out)
    }
}
