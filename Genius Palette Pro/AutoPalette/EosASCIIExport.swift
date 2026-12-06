import Foundation

/// Writes palettes as an Eos ASCII (.asc) file in the same shape the console exports:
/// `$ColorPalette n` / `Text` / `$$TypeChanList` (by-type leaders) / `$$Param chan param@value`.
/// Values are raw DMX counts in the personality's own resolution; a by-type leader's values are marked `u`, the channels
/// that track it `t`. Needs the show file so channel numbers and personalities are known.
enum EosASCIIExport {
    /// Eos parameter ids for the parameter names the generator uses.
    static let paramIDs: [String: Int] = [
        "Cyan": 9, "Magenta": 10, "Yellow": 11, "Red": 12, "Green": 13, "Blue": 14, "White": 51, "Cool White": 52, "Warm White": 53,
        "Amber": 48, "Indigo": 50, "Lime": 20675, "Deep Red": 63255, "UV": 4091, "CTO": 61, "CTB": 59, "CTC": 1719, "Tint": 10562,
        "Color_Wheel_1": 199, "Gobo_Wheel_1": 200, "Gobo_Wheel_2": 219, "Animation_Wheel": 230,
        "Shutter_Strobe": 204, "Zoom": 79, "Iris": 73, "Focus": 78,
        "Frame_Thrust_A": 212, "Frame_Angle_A": 211, "Frame_Thrust_B": 214, "Frame_Angle_B": 213,
        "Frame_Thrust_C": 216, "Frame_Angle_C": 215, "Frame_Thrust_D": 218, "Frame_Angle_D": 217, "Frame_Assembly": 220,
    ]

    struct Result { var text: String; var warnings: [String]; var errors: [String] }

    /// One fixture type taking part: which personality, its leader channel, and every channel patched with it.
    struct TypeInfo { var name: String; var personality: EosPersonality?; var leader: Int; var followers: [Int] }

    static func types(loaded: [LoadedFixture], names: [String], personalities: [EosPersonality?], show: EosShow) -> [TypeInfo] {
        loaded.indices.map { i in
            let p = personalities[i]
            let chans = p.map { pid in show.chanPersonality.filter { $0.value == pid.id && $0.key < 1_000_000 }.map(\.key).sorted() } ?? []
            return TypeInfo(name: names[i], personality: p, leader: loaded[i].leader, followers: chans.filter { $0 != loaded[i].leader })
        }
    }

    /// Everything that stops the export being trustworthy, or that the user should know about.
    static func check(_ types: [TypeInfo], show: EosShow, byType: Bool) -> (errors: [String], warnings: [String]) {
        var errors: [String] = [], warnings: [String] = []
        for t in types {
            guard let p = t.personality else { errors.append("\(t.name): no Eos personality chosen. Pick one in Eos compatibility."); continue }
            if byType {
                if let at = show.chanPersonality[t.leader] {
                    if at != p.id { errors.append("\(t.name): leader channel \(t.leader) is patched as \(show.personality(at)?.title ?? "personality \(at)"), not \(p.title).") }
                } else { errors.append("\(t.name): leader channel \(t.leader) isn't patched in the show file.") }
            }
            if t.followers.isEmpty && !byType { warnings.append("\(t.name): no channels of this type are patched in the show, so palettes would be empty.") }
        }
        return (errors, warnings)
    }

    static func asc(_ palettes: [Palette], types: [TypeInfo], show: EosShow, byType: Bool, preamble: [String] = []) -> Result {
        var warnings: [String] = [], errors: [String] = []
        var out: [String] = ["Ident 3:0", "Manufacturer ETC", "Console Eos", "$$Format 3.20"]
        if !show.softwareLine.isEmpty { out.append(show.softwareLine) }
        out.append("$$Title AutoPalette")
        out.append(" ")
        out += preamble

        var skipped = Set<String>()
        for pal in palettes {
            // Encode each fixture's values once, then lay them out per channel.
            var perFixture: [Int: [String]] = [:]
            for v in pal.values {
                guard v.fixture < types.count, let pers = types[v.fixture].personality else { continue }
                guard let (id, scale) = target(v, pers) else {
                    skipped.insert("\(types[v.fixture].name): \(v.param) isn't in the Eos personality, so it was left out of \(pal.label).")
                    continue
                }
                let raw: Double = v.dmx.map { $0 * scale } ?? (v.value / 100 * scale)
                let n = Int(min(max(raw.rounded(), 0), scale))
                perFixture[v.fixture, default: []].append("\(id)@%@\(n)")
            }
            if perFixture.isEmpty { continue }

            let usedTypes = perFixture.keys.sorted()
            out.append("$\(pal.type == .color ? "ColorPalette" : "BeamPalette") \(pal.number)")
            out.append("   Text \(pal.label)")
            if byType {
                let leaders = usedTypes.map { types[$0].leader }.sorted()
                for chunk in stride(from: 0, to: leaders.count, by: 9) {
                    out.append("   $$TypeChanList " + leaders[chunk..<min(chunk + 9, leaders.count)].map { String(format: "%6d", $0) }.joined())
                }
            }
            out.append(" ")
            var rows: [(chan: Int, tokens: [String])] = []
            for i in usedTypes {
                let t = types[i], vals = perFixture[i]!
                if byType {
                    rows.append((t.leader, vals.map { $0.replacingOccurrences(of: "@%@", with: "@u") }))
                    for c in t.followers { rows.append((c, vals.map { $0.replacingOccurrences(of: "@%@", with: "@t") })) }
                } else {
                    for c in ([t.leader] + t.followers) where show.chanPersonality[c] == t.personality?.id {
                        rows.append((c, vals.map { $0.replacingOccurrences(of: "@%@", with: "@") }))
                    }
                }
            }
            for r in rows.sorted(by: { $0.chan < $1.chan }) {
                var line = "   $$Param  \(r.chan)"
                for tok in r.tokens {
                    if line.count + tok.count > 72 { out.append(line + " "); line = "   $$Param  \(r.chan)" }
                    line += " " + tok
                }
                out.append(line + " ")
            }
            out.append(" ")
        }
        warnings = skipped.sorted()
        if palettes.isEmpty { errors.append("Nothing selected.") }
        return Result(text: out.joined(separator: "\n") + "\n", warnings: warnings, errors: errors)
    }

    /// Eos parameter id and full-scale DMX count (255 / 65535) for a value on this personality.
    static func target(_ v: ParamValue, _ p: EosPersonality) -> (Int, Double)? {
        if let off = v.offset, let c = p.channel(at: off) { return (c.param, Double(scaleFor(c.bytes))) }
        guard let id = paramIDs[v.param], let c = p.channels.first(where: { $0.param == id }) else { return nil }
        return (id, Double(scaleFor(c.bytes)))
    }
    private static func scaleFor(_ bytes: Int) -> Int { bytes >= 2 ? 65535 : 255 }
}
