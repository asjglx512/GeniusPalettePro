import Foundation

/// A fixture personality as stored in an Eos ASCII show file (`$Personality` records).
struct EosPersonality: Identifiable {
    struct Slot { var dmxFrom: Int; var dmxTo: Int; var userMin: Double; var userMax: Double; var label: String }
    struct Chan { var param: Int; var bytes: Int; var offset: Int; var slots: [Slot] = [] }
    var id: Int
    var manufacturer = "", model = ""
    var footprint = 0
    var dcid = ""
    var channels: [Chan] = []
    var patchedCount = 0
    var title: String { "\(manufacturer.replacingOccurrences(of: "_", with: " ")) \(model.replacingOccurrences(of: "_", with: " "))" }
    func channel(at offset: Int) -> Chan? { channels.first { $0.offset == offset } }
}

struct EosShow {
    var title = ""
    var personalities: [EosPersonality] = []
    var paramNames: [Int: String] = [:]
    var chanPersonality: [Int: Int] = [:]      // patched channel -> personality id (first part only)
    var palettes: [String: String] = [:]       // existing palettes: "Color_Palette|12" -> label

    var softwareLine = ""
    func personality(_ id: Int) -> EosPersonality? { personalities.first { $0.id == id } }
    func name(_ param: Int) -> String { paramNames[param] ?? "param \(param)" }
}

enum EosASCII {
    /// Reads personalities, parameter names and patch counts from an Eos `.asc` export. Ignores everything else.
    static func parse(_ text: String) -> EosShow {
        var show = EosShow()
        var cur: EosPersonality?
        var patch: [Int: Int] = [:]
        func flush() { if let c = cur { show.personalities.append(c) }; cur = nil }

        var palKey: String?
        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("$ColorPalette ") || line.hasPrefix("$BeamPalette ") {
                flush()
                let isColor = line.hasPrefix("$ColorPalette")
                let num = line.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                palKey = (isColor ? "Color_Palette|" : "Beam_Palette|") + num
                show.palettes[palKey!] = ""
                return
            }
            if let k = palKey, line.hasPrefix("Text ") { show.palettes[k] = String(line.dropFirst(5)); palKey = nil; return }
            if line.hasPrefix("$") && !line.hasPrefix("$$") { palKey = nil }
            if line.hasPrefix("$Personality ") {
                flush()
                if let id = Int(line.dropFirst(13).trimmingCharacters(in: .whitespaces)) { cur = EosPersonality(id: id) }
            } else if line.hasPrefix("$Patch ") {
                let f = line.split(separator: " ")
                if f.count > 2, let p = Int(f[2]) { patch[p, default: 0] += 1 }
                if f.count > 5, let c = Int(f[1]), let p = Int(f[2]), Int(f[5]) == 1 { show.chanPersonality[c] = p }
                flush()
            } else if line.hasPrefix("$ParamType ") {
                let f = line.split(separator: " ", omittingEmptySubsequences: true)
                if f.count >= 4, let id = Int(f[1]) { show.paramNames[id] = String(f[3]) }
                flush()
            } else if line.hasPrefix("$$Software Version ") {
                show.softwareLine = line
            } else if line.hasPrefix("$$Title ") {
                show.title = String(line.dropFirst(8))
            } else if line.hasPrefix("$") && !line.hasPrefix("$$") {
                flush()
            } else if cur != nil {
                if line.hasPrefix("$$Manuf ") { cur!.manufacturer = String(line.dropFirst(8)) }
                else if line.hasPrefix("$$Model ") { cur!.model = String(line.dropFirst(8)) }
                else if line.hasPrefix("$$Dcid ") { cur!.dcid = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
                else if line.hasPrefix("$$Footprint ") { cur!.footprint = Int(line.dropFirst(12).trimmingCharacters(in: .whitespaces)) ?? 0 }
                else if line.hasPrefix("$$PersChan ") {
                    let f = line.dropFirst(11).split(separator: " ", omittingEmptySubsequences: true).compactMap { Int($0) }
                    if f.count >= 3 { cur!.channels.append(.init(param: f[0], bytes: f[1], offset: f[2])) }
                } else if line.hasPrefix("$$PersSlot ") {
                    let f = line.dropFirst(11).split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
                    if f.count >= 5, !cur!.channels.isEmpty, let a = Int(f[0]), let b = Int(f[1]), let lo = Double(f[3]), let hi = Double(f[4]) {
                        cur!.channels[cur!.channels.count - 1].slots.append(.init(dmxFrom: a, dmxTo: b, userMin: lo, userMax: hi, label: f.count > 5 ? String(f[5]) : ""))
                    }
                }
            }
        }
        flush()
        for i in show.personalities.indices { show.personalities[i].patchedCount = patch[show.personalities[i].id] ?? 0 }
        return show
    }

    static func load(url: URL) throws -> EosShow {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let show = parse(text)
        if show.personalities.isEmpty { throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "No fixture personalities found: is this an Eos ASCII (.asc) export?"]) }
        return show
    }
}

// MARK: - compatibility

struct CompatIssue: Identifiable {
    enum Level: Int, Comparable { case info, warning, error; static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue } }
    let id = UUID()
    var level: Level
    var text: String
}

struct CompatReport {
    var personality: EosPersonality
    var issues: [CompatIssue]
    var worst: CompatIssue.Level { issues.map(\.level).max() ?? .info }
    /// True when nothing is wrong enough to make palettes land in the wrong place.
    var safe: Bool { worst < .error }
}

enum EosCompat {
    /// Eos parameter ids each GDTF attribute is expected to appear as. Only listed attributes are checked.
    static let expected: [String: [Int]] = [
        "Dimmer": [1], "Pan": [2], "Tilt": [3], "Shutter1": [204],
        "ColorSub_C": [9], "ColorSub_M": [10], "ColorSub_Y": [11], "CTO": [61], "CTB": [59], "CTC": [1719], "Tint": [10562],
        "Color1": [199], "Gobo1": [200], "Gobo2": [219], "Zoom": [79], "Iris": [73], "Focus1": [78], "Focus2": [78],
        "Blade1A": [212], "Blade1Rot": [211], "Blade2A": [214], "Blade2Rot": [213], "Blade3A": [216], "Blade3Rot": [215], "Blade4A": [218], "Blade4Rot": [217], "ShaperRot": [220],
        "Frost1": [57674, 76], "Frost2": [76, 57674],
        "ColorAdd_R": [12], "ColorAdd_G": [13], "ColorAdd_B": [14], "ColorAdd_W": [51], "ColorAdd_WW": [53], "ColorAdd_CW": [52],
        "ColorAdd_C": [9], "ColorAdd_M": [10], "ColorAdd_Y": [11], "ColorAdd_RY": [48], "ColorAdd_GY": [20675],
        "ColorAdd_UV": [4091], "ColorAdd_A": [48], "ColorAdd_DR": [63255], "ColorAdd_I": [50],
    ]

    /// Words in a fixture name, with the differences between GDTF and Eos naming smoothed out ("Series 3" is "S3", "LED" and beam angles are noise).
    private static func tokens(_ s: String) -> Set<String> {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: "series[ _]*(\\d)", with: "s$1", options: .regularExpression)
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return Set(words.filter { $0 != "led" && $0 != "fixture" && $0.range(of: "^\\d+deg$", options: .regularExpression) == nil })
    }

    /// Best guess at which personality in the show matches a GDTF fixture + mode. Nil when nothing is close enough.
    static func guess(fixture: Fixture, mode: String, in show: EosShow) -> EosPersonality? {
        let want = tokens(fixture.name), modeT = tokens(mode)
        guard !want.isEmpty else { return nil }
        var best: (EosPersonality, Int)?
        for p in show.personalities {
            let have = tokens(p.model)
            let common = want.intersection(have).count
            guard common >= 2, common >= want.count - 1 else { continue }
            var score = common * 10 - (have.count - common) * 2 - (want.count - common)
            if !modeT.isEmpty && modeT.isSubset(of: have) { score += 15 }
            if p.patchedCount > 0 { score += 3 }
            if best == nil || score > best!.1 { best = (p, score) }
        }
        return best?.0
    }

    static func check(fixture: Fixture, mode modeName: String, against p: EosPersonality) -> CompatReport {
        var issues: [CompatIssue] = []
        guard let mode = fixture.modes.first(where: { $0.name == modeName }) else { return CompatReport(personality: p, issues: []) }
        func add(_ l: CompatIssue.Level, _ t: String) { issues.append(CompatIssue(level: l, text: t)) }

        var seen = Set<Int>()
        let chans = mode.channels.filter { seen.insert($0.offset).inserted }.sorted { $0.offset < $1.offset }
        let gFootprint = chans.map { $0.offset + $0.bytes - 1 }.max() ?? 0
        if gFootprint != p.footprint {
            add(.error, "Footprint differs: the GDTF mode uses \(gFootprint) DMX channels, the Eos personality \(p.footprint). They are probably different DMX modes.")
        }

        var checked = 0, unchecked = 0
        for c in chans {
            guard let ids = expected[c.attribute] else { unchecked += 1; continue }
            checked += 1
            guard let e = p.channel(at: c.offset) else {
                add(.error, "DMX \(c.offset) (\(c.attribute)): the Eos personality has no channel here.")
                continue
            }
            if e.bytes != c.bytes { add(.error, "DMX \(c.offset) (\(c.attribute)): \(c.bytes)-byte in the GDTF but \(e.bytes)-byte in Eos.") }
            if !ids.contains(e.param) {
                // Another parameter on the same channel is only worth a warning for the ones palettes are built from.
                add(.warning, "DMX \(c.offset): the GDTF has \(c.attribute) but Eos has \(EosShowNames.name(e.param)).")
            }
        }
        for e in p.channels where !chans.contains(where: { $0.offset == e.offset }) {
            add(.warning, "DMX \(e.offset): Eos has \(EosShowNames.name(e.param)) but the GDTF mode has no channel there.")
        }

        // Ranges: direction and span of everything palettes are stepped across.
        var done = Set<String>()
        for rf in mode.rangeFunctions where PaletteGenerator.rangeAttrs[rf.attribute] != nil && done.insert(rf.attribute).inserted {
            guard let e = p.channel(at: rf.offset), let s = e.slots.first(where: { $0.dmxFrom != $0.dmxTo }) else { continue }
            let eosHighIsMax = (s.dmxTo > s.dmxFrom) == (s.userMax > s.userMin)   // does a higher DMX value mean a higher user value?
            if rf.attribute == "Zoom" {
                let lo = min(rf.physFrom, rf.physTo), hi = max(rf.physFrom, rf.physTo)
                let gdtfHighIsWide = rf.physTo > rf.physFrom
                let eosHighIsWide = eosHighIsMax   // Eos zoom user values are degrees: bigger = wider
                if gdtfHighIsWide != eosHighIsWide { add(.error, "Zoom runs the opposite way round: palettes would put the beam at the wrong end.") }
                let dlo = abs(lo - min(s.userMin, s.userMax)), dhi = abs(hi - max(s.userMin, s.userMax))
                if dlo > 0.3 || dhi > 0.3 {
                    add(.info, String(format: "Zoom range: GDTF %@–%@°, Eos %@–%@°. Palettes are placed by position, so a %% step lands on the same beam on the real fixture and the export converts it into Eos degrees.",
                                      g(lo), g(hi), g(min(s.userMin, s.userMax)), g(max(s.userMin, s.userMax))))
                }
            } else if s.dmxFrom > s.dmxTo {
                add(.info, "\(PaletteGenerator.rangeAttrs[rf.attribute] ?? rf.attribute) runs backwards in Eos (0% is the high DMX value). The export converts positions to match.")
            }
        }

        add(.info, "Color wheel and gobo slot positions can't be checked: an Eos show file doesn't store them, so they come from the GDTF's DMX values.")
        if unchecked > 0 { add(.info, "\(checked) channels were compared; \(unchecked) others (pan, tilt, effects, ...) aren't used by any palette and weren't.") }
        issues.sort { $0.level > $1.level }
        return CompatReport(personality: p, issues: issues)
    }

    /// The value Eos should receive for a range parameter, in the console's own units.
    /// With a personality it converts the DMX position through that personality's slot; without one it falls back to the GDTF's.
    static func consoleValue(_ v: ParamValue, personality p: EosPersonality?) -> Double {
        guard let dmx = v.dmx, let off = v.offset else { return v.fallback ?? v.value }
        guard let p, let e = p.channel(at: off), let s = e.slots.first(where: { $0.dmxFrom != $0.dmxTo }) else { return v.fallback ?? v.value }
        var scale = 1.0
        for _ in 0..<max(e.bytes, 1) { scale *= 256 }
        let abs = dmx * (scale - 1)
        let t = (abs - Double(s.dmxFrom)) / Double(s.dmxTo - s.dmxFrom)
        return PaletteGenerator.r2(s.userMin + t * (s.userMax - s.userMin))
    }
}

/// Parameter names for messages, filled from the loaded show file (falls back to the id).
enum EosShowNames {
    static var table: [Int: String] = [:]
    static func name(_ id: Int) -> String { table[id] ?? "parameter \(id)" }
}
