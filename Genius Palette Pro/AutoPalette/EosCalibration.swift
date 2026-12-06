import Foundation

// Eos's own colour calibration, read from the user's copy of the Eos fixture library (EOS_FixtureLib_*.zip).
// Two kinds of record are used:
//  * CMY fixtures: a mesh mapping CMY flag levels to colour (xy), in JSON inside release_fix.dat.
//  * LED fixtures: the spectrum of every emitter, as JSON or as a binary record; reduced here to XYZ.
// Only a compact summary is cached on disk. The library's own data is never bundled with the app.

struct MeshPart: Codable { var verts: [[Double]]; var cells: [[Int]]; var levels: [[Double]] }

struct CalRecord: Codable, Identifiable {
    enum Kind: String, Codable { case cmy, emitters }
    var id: String
    var name: String
    var kind: Kind
    var uuid: String? = nil                      // matches the DCID of an Eos personality
    var emitters: [String: [Double]] = [:]       // emitter parameter name -> XYZ at 100% (relative units, shared within a record)
    var parts: [MeshPart] = []                   // CMY mesh
    var white: [Double] = []                     // xy of the open beam (CMY records)
    var spectra: [String: [Double]] = [:]        // emitter parameter name -> spectrum, 380-780 nm in 10 nm steps (same units as emitters)
    var offset: Int? = nil                       // where the record sits in release_fix.dat; personalities point at it with spectrum_offset
}

struct Calibration: Codable {
    var sourceName: String
    var records: [CalRecord]
    func record(_ id: String) -> CalRecord? { records.first { $0.id == id } }
}

enum CalibrationStore {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AutoPalette", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("EosCalibration.json")
    }
    static func load() -> Calibration? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Calibration.self, from: $0) } }
    static func save(_ c: Calibration) { try? JSONEncoder().encode(c).write(to: url) }
    static func clear() { try? FileManager.default.removeItem(at: url) }
}

// MARK: - reading the library

enum CalibrationImport {
    struct Failure: LocalizedError { var errorDescription: String? }

    static func run(zipURL: URL) throws -> Calibration {
        let scoped = zipURL.startAccessingSecurityScopedResource()
        defer { if scoped { zipURL.stopAccessingSecurityScopedResource() } }
        let zip = ZipReader(data: try Data(contentsOf: zipURL, options: .mappedIfSafe))
        let entries = try zip.entries()
        func find(_ suffix: String) -> ZipReader.Entry? { entries.first { $0.name.hasSuffix(suffix) } }
        guard let fixE = find("release_fix.dat") else { throw Failure(errorDescription: "This doesn't look like an Eos fixture library: release_fix.dat is missing.") }
        let fix = try zip.read(entry: fixE)
        var records = jsonRecords(fix)
        if let cieE = find("CIE 1931 Standard Observer 2 Degree.spectrum"), let cie = try? zip.read(entry: cieE) {
            records += binaryRecords(fix, cie: cie)
        }
        var seen = Set<String>()
        records = records.filter { seen.insert($0.id).inserted }
        if records.isEmpty { throw Failure(errorDescription: "No color calibration records were found in that file.") }
        return Calibration(sourceName: zipURL.lastPathComponent, records: records)
    }

    /// Eos parameter name for an emitter channel name from a library record ("DeepRed" -> "Deep Red").
    private static func emitterParam(_ name: String) -> String? {
        let key = name.lowercased().filter { $0.isLetter }
        let alias = ["deepred": "Deep Red", "royalblue": "Blue", "coolwhite": "Cool White", "warmwhite": "Warm White", "amber": "Amber", "lime": "Lime"]
        if let a = alias[key] { return a }
        return EosASCIIExport.paramIDs.keys.first { $0.lowercased().filter { $0.isLetter } == key }
    }

    // JSON records ------------------------------------------------------------

    private static func jsonRecords(_ d: Data) -> [CalRecord] {
        var out: [CalRecord] = []
        let marker = Array("\"$schema_id\"".utf8)
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            var i = 0
            while i < b.count - marker.count {
                guard b[i] == marker[0], b[i + 1] == marker[1], (0..<marker.count).allSatisfy({ b[i + $0] == marker[$0] }) else { i += 1; continue }
                var s = i; while s > 0 && b[s] != UInt8(ascii: "{") { s -= 1 }
                // Walk to the matching close brace, ignoring braces inside strings.
                var depth = 0, j = s, inStr = false, esc = false
                while j < b.count {
                    let c = b[j]
                    if inStr { if esc { esc = false } else if c == UInt8(ascii: "\\") { esc = true } else if c == UInt8(ascii: "\"") { inStr = false } }
                    else if c == UInt8(ascii: "\"") { inStr = true }
                    else if c == UInt8(ascii: "{") { depth += 1 }
                    else if c == UInt8(ascii: "}") { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                if j < b.count, let rec = jsonRecord(Data(bytes: b.baseAddress! + s, count: j - s + 1)) { out.append(rec) }
                i = max(j, i + marker.count)
            }
        }
        return out
    }

    private static func jsonRecord(_ data: Data) -> CalRecord? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let name = o["name"] as? String else { return nil }
        let uuid = ((o["carallon"] as? [[String: Any]])?.first?["uuid"] as? String)?.lowercased()
        let channels = o["channels"] as? [[String: Any]] ?? []
        func xyz(_ ch: [String: Any]) -> [Double]? {
            guard let sp = ch["spectra"] as? [[String: Any]] else { return nil }
            let best = sp.max { (($0["intensity"] as? Double) ?? 0) < (($1["intensity"] as? Double) ?? 0) }
            return (best?["tristimulus_xyz"] as? [Double]).flatMap { $0.count == 3 ? $0 : nil }
        }
        let id = "json:\(name):\(uuid ?? "")"
        if let meshes = o["cmy_meshes"] as? [[String: Any]], let m = meshes.first {
            func pts(_ k: String) -> [[[Double]]] { (m[k] as? [[[Double]]]) ?? [] }
            let verts = pts("mesh_vertices"), levels = pts("cmy_levels")
            let cells = (m["mesh_cells"] as? [[[Int]]]) ?? []
            guard !verts.isEmpty, verts.count == levels.count, verts.count == cells.count else { return nil }
            var rec = CalRecord(id: id, name: name, kind: .cmy, uuid: uuid)
            rec.parts = (0..<verts.count).map { MeshPart(verts: verts[$0], cells: cells[$0], levels: levels[$0]) }
            if let w = channels.first(where: { ($0["name"] as? String) == "White" }), let v = xyz(w), v.reduce(0, +) > 0 {
                let s = v.reduce(0, +); rec.white = [v[0] / s, v[1] / s]
            }
            return rec
        }
        var em: [String: [Double]] = [:]
        for ch in channels where (ch["method"] as? String) == "additive" {
            if let n = ch["name"] as? String, let p = emitterParam(n), let v = xyz(ch) { em[p] = v }
        }
        guard em.count >= 2 else { return nil }
        var rec = CalRecord(id: id, name: name, kind: .emitters, uuid: uuid)
        rec.emitters = em
        return rec
    }

    // Binary emitter records --------------------------------------------------
    // [count][param ids...][1][name length][name\0][380.0][1.0][samples][spectra][spectra * samples doubles]

    private static func binaryRecords(_ d: Data, cie: Data) -> [CalRecord] {
        guard cie.count >= 32 + 1203 * 8 else { return [] }
        let table: [Double] = cie.withUnsafeBytes { r in (0..<1203).map { r.loadUnaligned(fromByteOffset: 32 + $0 * 8, as: Double.self) } }
        let xb = Array(table[0..<401]), yb = Array(table[401..<802]), zb = Array(table[802..<1203])
        let idName = Dictionary(EosASCIIExport.paramIDs.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        var out: [CalRecord] = []
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            func i32(_ p: Int) -> Int { p >= 0 && p + 4 <= b.count ? Int(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: p, as: Int32.self))) : -1 }
            var a = 128
            while a < b.count - 40 {
                // 380.0 then 1.0 as little-endian doubles
                guard b[a + 5] == 0xC0, b[a + 6] == 0x77, b[a + 7] == 0x40, b[a + 14] == 0xF0, b[a + 15] == 0x3F,
                      (0..<5).allSatisfy({ b[a + $0] == 0 }), (8..<14).allSatisfy({ b[a + $0] == 0 }) else { a += 1; continue }
                defer { a += 1 }
                guard b[a - 1] == 0 else { continue }
                var nameLen = 0
                for l in 2...80 where i32(a - l - 4) == l && (0..<(l - 1)).allSatisfy({ b[a - l + $0] >= 0x20 && b[a - l + $0] < 0x7f }) { nameLen = l; break }
                guard nameLen > 0 else { continue }
                let name = String(decoding: UnsafeBufferPointer(rebasing: b[(a - nameLen)..<(a - 1)]), as: UTF8.self)
                let flagPos = a - nameLen - 8
                guard i32(flagPos) == 1 else { continue }
                var k = 0
                for kk in 1...16 where i32(flagPos - 4 * kk - 4) == kk && (0..<kk).allSatisfy({ i32(flagPos - 4 * kk + 4 * $0) > 0 }) { k = kk; break }
                let n = i32(a + 16), ns = i32(a + 20)
                guard k > 0, n == 401, ns == k, a + 24 + ns * n * 8 <= b.count else { continue }
                var em: [String: [Double]] = [:]
                var sp: [String: [Double]] = [:]
                for e in 0..<ns {
                    let pid = i32(flagPos - 4 * k + 4 * e)
                    var X = 0.0, Y = 0.0, Z = 0.0
                    for w in 0..<n {
                        let v = raw.loadUnaligned(fromByteOffset: a + 24 + (e * n + w) * 8, as: Double.self)
                        X += v * xb[w]; Y += v * yb[w]; Z += v * zb[w]
                    }
                    em[idName[pid] ?? "param \(pid)"] = [X, Y, Z]
                    sp[idName[pid] ?? "param \(pid)"] = stride(from: 0, to: n, by: 10).map { w in raw.loadUnaligned(fromByteOffset: a + 24 + (e * n + w) * 8, as: Double.self) }
                }
                var rec = CalRecord(id: "bin:\(name):\((0..<k).map { String(i32(flagPos - 4 * k + 4 * $0)) }.joined(separator: ","))", name: name, kind: .emitters)
                rec.emitters = em
                rec.spectra = sp
                rec.offset = flagPos
                out.append(rec)
                a += ns * n * 8
            }
        }
        return out
    }
}

// MARK: - using it

enum CalibrationMatch {
    private static let stop: Set<String> = ["golden", "basic", "ex", "extended", "16b", "led", "fixture", "deg", "pro", "hd"]

    private static func tokens(_ s: String) -> Set<String> {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: "series[ _]*(\\d)", with: "s$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "s4[ _]+led", with: "s4led", options: .regularExpression)   // "S4 LED" and "S4LED" are the same thing
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var out = Set(words.filter { $0.range(of: "^\\d+deg$", options: .regularExpression) == nil })
        for w in words where w.count == 2 && w.hasPrefix("s") && w.last!.isNumber { out.insert(String(w.last!)) }   // "S2" is also "2"
        return out
    }

    /// The library record for a fixture: the personality's DCID if known, else a strict name match
    /// (every word of the record's name must appear in the fixture's name or mode, so a "Viper Performance" record is never
    /// silently borrowed for a Viper XIP). Nil when nothing matches.
    static func auto(_ cal: Calibration, fixture: Fixture, mode: String, dcid: String?, emitterParams: Set<String>) -> CalRecord? {
        if let d = dcid?.lowercased(), let r = cal.records.first(where: { $0.uuid == d }) { return r }
        let want = tokens(fixture.name + " " + mode)
        var best: (CalRecord, Int)?
        for r in cal.records {
            let have = tokens(r.name).subtracting(stop)
            guard have.count >= 2, have.isSubset(of: want) else { continue }
            if r.kind == .emitters, !emitterParams.isEmpty, !emitterParams.isSubset(of: Set(r.emitters.keys)) { continue }
            let score = have.count * 10 + (r.kind == .emitters ? r.emitters.count : 0) + (tokens(r.name).intersection(tokens(mode)).isEmpty ? 0 : 5)
            if best == nil || score > best!.1 { best = (r, score) }
        }
        return best?.0
    }

    /// Same match as `auto`, for a library entry that has no GDTF behind it: the DCID first, then every word of the record's name.
    static func byName(_ cal: Calibration, name: String, dcid: String?) -> CalRecord? {
        if let d = dcid?.lowercased(), let r = cal.records.first(where: { $0.uuid == d }) { return r }
        let want = tokens(name)
        var best: (CalRecord, Int)?
        for r in cal.records {
            let have = tokens(r.name).subtracting(stop)
            guard have.count >= 2, have.isSubset(of: want) else { continue }
            let score = have.count
            if best == nil || score > best!.1 { best = (r, score) }
        }
        return best?.0
    }

    /// Records a user can pick by hand for a fixture of this kind.
    static func candidates(_ cal: Calibration, kind: CalRecord.Kind, emitterParams: Set<String>) -> [CalRecord] {
        cal.records.filter { r in
            r.kind == kind && (kind == .cmy || emitterParams.isEmpty || emitterParams.isSubset(of: Set(r.emitters.keys)))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

enum MeshSolver {
    struct Result { var c: Double; var m: Double; var y: Double; var deltaXY: Double }

    /// CIE 1976 u'v': the space Eos's meshes are stored in.
    private static func uv(_ x: Double, _ y: Double) -> (Double, Double) {
        let d = -2 * x + 12 * y + 3
        return (4 * x / d, 9 * y / d)
    }

    /// Mesh levels are how open each flag is (1 = out of the beam), so the insertion the console wants is 1 - level.
    private static func lookup(_ rec: CalRecord, x gx: Double, y gy: Double) -> (Double, Double, Double)? {
        let (x, y) = uv(gx, gy)
        for part in rec.parts {
            for cell in part.cells where cell.count == 3 && cell.allSatisfy({ $0 >= 1 && $0 <= part.verts.count }) {
                // Eos numbers mesh points from 1.
                let a = part.verts[cell[0] - 1], b = part.verts[cell[1] - 1], c = part.verts[cell[2] - 1]
                let d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
                if abs(d) < 1e-12 { continue }
                let l1 = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / d
                let l2 = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / d
                let l3 = 1 - l1 - l2
                let eps = -1e-9
                if l1 >= eps, l2 >= eps, l3 >= eps {
                    let la = part.levels[cell[0] - 1], lb = part.levels[cell[1] - 1], lc = part.levels[cell[2] - 1]
                    func mix(_ i: Int) -> Double { 1 - min(max(l1 * la[i] + l2 * lb[i] + l3 * lc[i], 0), 1) }
                    return (mix(0), mix(1), mix(2))
                }
            }
        }
        return nil
    }

    /// CMY levels that put the fixture's beam at the gel's colour, from Eos's own mesh. Outside the reachable gamut the target is
    /// pulled toward the open beam until it fits, like the emitter solver.
    static func solve(gel: Gel, record rec: CalRecord) -> Result {
        if let l = lookup(rec, x: gel.x, y: gel.y) { return Result(c: l.0, m: l.1, y: l.2, deltaXY: 0) }
        let w = rec.white.count == 2 ? rec.white : [0.3127, 0.329]
        var lo = 0.0, hi = 1.0
        var found = lookup(rec, x: w[0], y: w[1]) ?? (0, 0, 0)
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if let l = lookup(rec, x: gel.x + (w[0] - gel.x) * mid, y: gel.y + (w[1] - gel.y) * mid) { hi = mid; found = l } else { lo = mid }
        }
        let dx = (w[0] - gel.x) * hi, dy = (w[1] - gel.y) * hi
        return Result(c: found.0, m: found.1, y: found.2, deltaXY: hypot(dx, dy))
    }
}
