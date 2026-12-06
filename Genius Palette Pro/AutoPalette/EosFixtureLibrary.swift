import Foundation

/// The Eos fixture library's personalities (`release_fxd.idx` in the library zip). Each record is a small LZ4-compressed JSON
/// document describing one personality: its DMX channels, the Eos parameter each drives, and the slots/ranges on it.
/// Importing keeps the decompressed stream plus an index, so any personality can be read back on demand.
struct LibEntry: Codable, Identifiable, Hashable {
    var id: String          // personality DCID
    var mfr: Int
    var model: String
    var mode: String
    var name: String
    var pos: Int            // byte offset of the record in the stored stream
    var title: String { (model + (mode.isEmpty ? "" : " " + mode)).replacingOccurrences(of: "_", with: " ") }
}

struct LibPersonality: Codable {
    struct Slot: Codable { var from: Int; var to: Int; var home: Int; var lo: Double; var hi: Double; var label: String; var band: String? = nil }
    struct Extra: Codable { var param: Int; var offset: Int; var bytes: Int; var band: String?; var label: String; var from: Int; var to: Int; var lo: Double; var hi: Double; var firstState: Bool; var onlyRange: Bool }
    struct Chan: Codable, Identifiable { var id = UUID(); var param: Int; var offsets: [Int]; var home: Int; var slots: [Slot] }
    var entry: LibEntry
    var channels: [Chan]
    var spectrum: Int? = nil        // bytes of colour spectrum data the library holds for this personality
    var spectrumOffset: Int? = nil
    var mixer: String? = nil        // colour mixing type, e.g. CMY or Add
    var extras: [Extra]? = nil
    var wheelDefs: [Int: String]? = nil   // wheel parameter -> wheel definition id, for slot names, colours and pictures
    var footprint: Int { channels.flatMap(\.offsets).max() ?? 0 }
}

enum EosFixtureLibrary {
    struct Failure: LocalizedError { var errorDescription: String? }

    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AutoPalette", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var indexURL: URL { dir.appendingPathComponent("EosFixtureIndex.json") }
    static var streamURL: URL { dir.appendingPathComponent("EosFixtures.dat") }

    static func loadIndex() -> [LibEntry] {
        (try? Data(contentsOf: indexURL)).flatMap { try? JSONDecoder().decode([LibEntry].self, from: $0) } ?? []
    }
    static var makersURL: URL { dir.appendingPathComponent("EosManufacturers.json") }
    static func loadManufacturers() -> [Int: String] {
        guard let d = try? Data(contentsOf: makersURL), let raw = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return Dictionary(raw.compactMap { k, v in Int(k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
    }
    static func clear() {
        for u in [indexURL, streamURL, makersURL, EosWheelLibrary.dataURL, EosWheelLibrary.picturesURL, EosParameterNames.url] { try? FileManager.default.removeItem(at: u) }
    }

    /// release_man.idx: a short header, then one record (8-byte size + LZ4 block) holding {"manufacturers":[{"id":..,"name":..}]}.
    static func readManufacturers(_ data: Data) -> [Int: String] {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Int: String] in
            let b = raw.bindMemory(to: UInt8.self)
            for start in 16..<min(48, b.count - 9) {
                var size = 0
                for k in 0..<8 { size = size << 8 | Int(b[start + k]) }
                guard size > 0, size < 5_000_000, let (bytes, _) = lz4(b, from: start + 8, size: size), bytes.first == 0x7B,
                      let j = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any],
                      let list = j["manufacturers"] as? [[String: Any]] else { continue }
                var out: [Int: String] = [:]
                for m in list { if let id = m["id"] as? Int, let n = m["name"] as? String { out[id] = n } }
                return out
            }
            return [:]
        }
    }

    /// Index files with one big record: a short header, then 8-byte size + LZ4 block holding a single JSON object.
    static func readSingle(_ data: Data) -> [String: Any]? {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [String: Any]? in
            let b = raw.bindMemory(to: UInt8.self)
            for start in 16..<min(48, b.count - 9) {
                var size = 0
                for k in 0..<8 { size = size << 8 | Int(b[start + k]) }
                guard size > 0, size < 80_000_000, let (bytes, _) = lz4(b, from: start + 8, size: size), bytes.first == 0x7B,
                      let j = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any] else { continue }
                return j
            }
            return nil
        }
    }

    // MARK: LZ4 block

    /// Decodes one LZ4 block that expands to `size` bytes. Returns the bytes and the position after the block.
    static func lz4(_ b: UnsafeBufferPointer<UInt8>, from start: Int, size: Int) -> ([UInt8], Int)? {
        var out = [UInt8](); out.reserveCapacity(size)
        var i = start
        let n = b.count
        while out.count < size {
            guard i < n else { return nil }
            let t = Int(b[i]); i += 1
            var l = t >> 4
            if l == 15 { while true { guard i < n else { return nil }; let x = Int(b[i]); i += 1; l += x; if x != 255 { break } } }
            guard i + l <= n else { return nil }
            out.append(contentsOf: b[i..<(i + l)]); i += l
            if out.count >= size { break }
            guard i + 1 < n else { return nil }
            let off = Int(b[i]) | Int(b[i + 1]) << 8; i += 2
            var m = t & 15
            if m == 15 { while true { guard i < n else { return nil }; let x = Int(b[i]); i += 1; m += x; if x != 255 { break } } }
            m += 4
            guard off > 0, off <= out.count else { return nil }
            for _ in 0..<m { out.append(out[out.count - off]) }
        }
        return (out, i)
    }

    /// Walks the stream: each record is an 8-byte big-endian decompressed size followed by an LZ4 block. A few user-made
    /// fixtures appear as plain JSON (`{`), which have a different layout and are skipped.
    static func walk(_ data: Data, _ visit: (Int, [String: Any]) -> Void) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            var pos = 0
            while pos + 8 < b.count {
                if b[pos] == 0x0A { pos += 1; continue }
                if b[pos] == 0x7B {                       // plain JSON: find its end by brace depth
                    var depth = 0, inStr = false, esc = false, j = pos
                    while j < b.count {
                        let c = b[j]
                        if inStr { if esc { esc = false } else if c == 0x5C { esc = true } else if c == 0x22 { inStr = false } }
                        else if c == 0x22 { inStr = true } else if c == 0x7B { depth += 1 } else if c == 0x7D { depth -= 1; if depth == 0 { j += 1; break } }
                        j += 1
                    }
                    pos = j; continue
                }
                var size = 0
                for k in 0..<8 { size = size << 8 | Int(b[pos + k]) }
                guard size > 0, size < 20_000_000, let (bytes, end) = lz4(b, from: pos + 8, size: size) else { return }
                if let obj = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any] { visit(pos, obj) }
                pos = end
            }
        }
    }

    // MARK: import

    static func importZip(_ zipURL: URL) throws -> Int {
        let scoped = zipURL.startAccessingSecurityScopedResource()
        defer { if scoped { zipURL.stopAccessingSecurityScopedResource() } }
        let zip = ZipReader(data: try Data(contentsOf: zipURL, options: .mappedIfSafe))
        guard let e = try zip.entries().first(where: { $0.name.hasSuffix("release_fxd.idx") }) else {
            throw Failure(errorDescription: "release_fxd.idx isn't in that zip, so there are no fixture personalities to read.")
        }
        let data = try zip.read(entry: e)
        var index: [LibEntry] = []
        walk(data) { pos, j in
            guard let id = j["id"] as? String else { return }
            index.append(LibEntry(id: id.uppercased(), mfr: j["manufacturer"] as? Int ?? 0, model: j["modelstr"] as? String ?? "",
                                  mode: j["modestr"] as? String ?? "", name: j["name"] as? String ?? "", pos: pos))
        }
        guard !index.isEmpty else { throw Failure(errorDescription: "No fixture personalities were found in that library.") }
        if let me = try zip.entries().first(where: { $0.name.hasSuffix("release_man.idx") }), let md = try? zip.read(entry: me) {
            let names = readManufacturers(md)
            if !names.isEmpty, let enc = try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: names.map { (String($0.key), $0.value) })) { try? enc.write(to: makersURL, options: .atomic) }
        }
        // Wheel contents, colour names and gobo pictures.
        func part(_ suffix: String) -> Data? { try? zip.entries().first(where: { $0.name.hasSuffix(suffix) }).flatMap { try zip.read(entry: $0) } }
        if let w = part("release_whl.idx").flatMap(readSingle), let g = part("release_gel.idx").flatMap(readSingle), let o = part("release_gob.idx").flatMap(readSingle),
           let compact = EosWheelLibrary.build(wheels: w, gels: g, gobos: o, gelData: part("release_gel.dat"), cie: part("CIE 1931 Standard Observer 2 Degree.spectrum")), let pics = part("release_gob.dat") {
            try pics.write(to: EosWheelLibrary.picturesURL, options: .atomic)
            try compact.write(to: EosWheelLibrary.dataURL, options: .atomic)
            EosWheelLibrary.reset()
        }
        if let par = part("release_par.idx").flatMap(readSingle), let pn = EosParameterNames.build(par) { try pn.write(to: EosParameterNames.url, options: .atomic); EosParameterNames.reset() }
        try data.write(to: streamURL, options: .atomic)
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
        return index.count
    }

    // MARK: reading one personality

    static func personality(_ e: LibEntry) -> LibPersonality? {
        guard let data = try? Data(contentsOf: streamURL, options: .mappedIfSafe) else { return nil }
        return data.withUnsafeBytes { raw -> LibPersonality? in
            let b = raw.bindMemory(to: UInt8.self)
            var size = 0
            for k in 0..<8 { size = size << 8 | Int(b[e.pos + k]) }
            guard let (bytes, _) = lz4(b, from: e.pos + 8, size: size),
                  let j = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any] else { return nil }
            return parse(j, entry: e)
        }
    }

    static func parse(_ j: [String: Any], entry: LibEntry) -> LibPersonality {
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        var chans: [LibPersonality.Chan] = []
        var extras: [LibPersonality.Extra] = []
        // Mode parameters (gobo mode, colour mode...) have no DMX channel of their own; their range labels name the bands of the channels they switch.
        var modeBands: [Int: [(lo: Int, hi: Int, label: String)]] = [:]
        for c in (j["dmx_channels"] as? [[String: Any]]) ?? [] {
            guard (c["data_offset"] as? [Int])?.first == -1, let p = (c["parameters"] as? [[String: Any]])?.first, let id = p["parameter"] as? Int,
                  let st = (p["states"] as? [[String: Any]])?.first else { continue }
            modeBands[id] = ((st["ranges"] as? [[String: Any]]) ?? []).map { (Int(num($0["dmx_min"]) ?? 0), Int(num($0["dmx_max"]) ?? 0), ($0["label"] as? String ?? "").replacingOccurrences(of: "_", with: " ")) }
        }
        for c in (j["dmx_channels"] as? [[String: Any]]) ?? [] {
            let offs = (c["data_offset"] as? [Int]) ?? []
            guard !offs.isEmpty, offs[0] > 0, let p = (c["parameters"] as? [[String: Any]])?.first, let param = p["parameter"] as? Int else { continue }
            let home = Int(num(c["default"]) ?? 0)
            var slots: [LibPersonality.Slot] = []
            // Only states that don't depend on another channel's value are listed; the console resolves the rest itself.
            let states = (p["states"] as? [[String: Any]]) ?? []
            var pickIdx = states.firstIndex(where: { (($0["conditions"] as? [Any])?.isEmpty ?? true) })
            if pickIdx == nil, [199, 200, 219].contains(param), !states.isEmpty {
                // Wheels whose slot list depends on a mode channel (index / rotate / spin): the first state is the plain "select a slot" one.
                pickIdx = 0
            }
            let pick = pickIdx.map { states[$0] }
            // Every range of every state, for the palettes the app doesn't build by default.
            for (si, st) in states.enumerated() {
                var band: String? = nil
                if let modeParam = p["mode_parameter"] as? Int, let bands = modeBands[modeParam],
                   let cond = (st["conditions"] as? [[String: Any]])?.first(where: { ($0["parameter"] as? Int) == modeParam }),
                   let at = ((cond["ranges"] as? [[String: Any]])?.first).map({ Int(num($0["dmx_min"]) ?? 0) }) {
                    band = bands.first(where: { at >= $0.lo && at <= $0.hi })?.label
                }
                let rs = (st["ranges"] as? [[String: Any]]) ?? []
                for r in rs {
                    let from = Int(num(r["dmx_min"]) ?? 0), to = Int(num(r["dmx_max"]) ?? 0)
                    extras.append(.init(param: param, offset: offs[0], bytes: offs.count, band: band, label: (r["label"] as? String ?? "").replacingOccurrences(of: "_", with: " "),
                                        from: from, to: to, lo: num(r["user_min"]) ?? 0, hi: num(r["user_max"]) ?? 0, firstState: si == pickIdx, onlyRange: rs.count == 1))
                }
            }
            if let st = pick {
                for r in (st["ranges"] as? [[String: Any]]) ?? [] {
                    let from = Int(num(r["dmx_min"]) ?? 0), to = Int(num(r["dmx_max"]) ?? 0)
                    let lo = min(from, to), hi = max(from, to)
                    var h = (lo + hi + 1) / 2
                    switch r["center_hint"] as? String { case "Min"?: h = from; case "Max"?: h = to; default: break }
                    if home >= lo && home <= hi { h = home }
                    let ulo = num(r["user_min"]) ?? 0, uhi = num(r["user_max"]) ?? 0
                    var label = (r["label"] as? String ?? "").replacingOccurrences(of: "_", with: " ")
                    // Eos spells a bare "%" range out when it doesn't run 0 to 100 ("0 to 200%").
                    if label == "%" && uhi != 100 { label = String(format: "%g to %g%%", ulo, uhi) }
                    slots.append(.init(from: from, to: to, home: h, lo: ulo, hi: uhi, label: label))
                }
            }
            // Gobo wheels: the other modes (rotating, shaking) pick the same gobos again; list them under the mode's own name.
            if [200, 219].contains(param), let modeParam = p["mode_parameter"] as? Int, let bands = modeBands[modeParam] {
                for (si, st) in states.enumerated() where si > 0 {
                    guard let cond = ((st["conditions"] as? [[String: Any]])?.first(where: { ($0["parameter"] as? Int) == modeParam })),
                          let at = ((cond["ranges"] as? [[String: Any]])?.first).map({ Int(num($0["dmx_min"]) ?? 0) }),
                          let name = bands.first(where: { at >= $0.lo && at <= $0.hi })?.label else { continue }
                    for r in (st["ranges"] as? [[String: Any]]) ?? [] {
                        let l = (r["label"] as? String ?? "").lowercased()
                        guard l.hasPrefix("gobo_"), Int(l.dropFirst(5)) != nil else { continue }
                        let from = Int(num(r["dmx_min"]) ?? 0), to = Int(num(r["dmx_max"]) ?? 0)
                        slots.append(.init(from: from, to: to, home: (from + to + 1) / 2, lo: num(r["user_min"]) ?? 0, hi: num(r["user_max"]) ?? 0, label: l.replacingOccurrences(of: "_", with: " "), band: name))
                    }
                }
            }
            chans.append(.init(param: param, offsets: offs, home: home, slots: slots))
        }
        chans.sort { $0.offsets[0] < $1.offsets[0] }
        var defs: [Int: String] = [:]
        for w in (j["wheel_definitions"] as? [[String: Any]]) ?? [] { if let p = w["parameter"] as? Int, let d = w["dcid"] as? String { defs[p] = d.uppercased() } }
        return LibPersonality(entry: entry, channels: chans, spectrum: (j["spectrum_length"] as? NSNumber)?.intValue, spectrumOffset: (j["spectrum_offset"] as? NSNumber)?.intValue, mixer: j["color_mixer"] as? String, extras: extras, wheelDefs: defs.isEmpty ? nil : defs)
    }

    // MARK: writing .asc text

    /// The `$Personality` record for a library personality, in the layout Eos writes it.
    static func block(_ p: LibPersonality, id: Int, manufacturer: String = "Custom") -> [String] {
        var out = ["$Personality \(id)", "   $$Manuf \(manufacturer)", "   $$Model \(p.entry.name)", "   $$Dcid \(p.entry.id)", "   $$Footprint \(p.footprint)"]
        for c in p.channels {
            let o2 = c.offsets.count > 1 ? c.offsets[1] : 0
            out.append(String(format: "   $$PersChan %5d %5d %5d %5d %5d", c.param, c.offsets.count, c.offsets[0], o2, c.home))
            for s in c.slots {
                let inline = s.label.count <= 20
                if !inline { out.append("     $$PersSlText \(s.label)") }
                out.append(String(format: "    $$PersSlot %5d %5d %5d %11.6f %11.6f %@", s.from, s.to, s.home, s.lo, s.hi, inline ? s.label : ""))
            }
        }
        out.append(" ")
        return out
    }
}
