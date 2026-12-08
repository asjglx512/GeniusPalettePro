import Foundation
import CryptoKit

/// Builds an Eos personality from a GDTF mode when the library has nothing suitable, and names the parameters for the wizard.
enum PersonalityBuilder {
    /// Eos parameters the wizard offers, id and name (names as Eos writes them).
    static let catalogue: [(id: Int, name: String)] = [
        (1, "Intensity"), (2, "Pan"), (3, "Tilt"), (9, "Cyan"), (10, "Magenta"), (11, "Yellow"), (12, "Red"), (13, "Green"), (14, "Blue"),
        (48, "Amber"), (50, "Indigo"), (51, "White"), (52, "Cool White"), (53, "Warm White"), (59, "CTB"), (61, "CTO"), (73, "Iris"),
        (76, "Diffusion / Frost"), (78, "Edge / Focus"), (79, "Zoom"), (199, "Color Select"), (200, "Gobo Select"), (219, "Gobo Select 2"),
        (204, "Shutter Strobe"), (206, "Gobo Index/Rotate"), (221, "Gobo 2 Index/Rotate"),
        (211, "Frame Angle A"), (212, "Frame Thrust A"), (213, "Frame Angle B"), (214, "Frame Thrust B"),
        (215, "Frame Angle C"), (216, "Frame Thrust C"), (217, "Frame Angle D"), (218, "Frame Thrust D"), (220, "Frame Assembly"),
        (1719, "Color Temperature"), (4091, "UV"), (10562, "Tint"), (20675, "Lime"), (63255, "Deep Red"), (207, "Control"),
    ]
    static func name(_ id: Int) -> String { catalogue.first { $0.id == id }?.name ?? EosShowNames.table[id] ?? EosParameterNames.table[id] ?? "Parameter \(id)" }

    /// A stable DCID for a hand-made or GDTF-derived personality.
    static func dcid(_ seed: String) -> String {
        var b = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x40; b[8] = (b[8] & 0x3F) | 0x80
        let h = b.map { String(format: "%02X", $0) }.joined()
        return "\(h.prefix(8))-\(h.dropFirst(8).prefix(4))-\(h.dropFirst(12).prefix(4))-\(h.dropFirst(16).prefix(4))-\(h.dropFirst(20))"
    }

    static func fromGDTF(_ fx: Fixture, mode modeName: String, name: String) -> LibPersonality? {
        guard let mode = fx.modes.first(where: { $0.name == modeName }) ?? fx.modes.first, !mode.channels.isEmpty else { return nil }
        let model = name.replacingOccurrences(of: " ", with: "_")
        let entry = LibEntry(id: dcid("gdtf|" + name + "|" + mode.name), mfr: 0, model: model, mode: mode.name, name: model + "_" + mode.name.replacingOccurrences(of: " ", with: "_"), pos: -1)
        var chans: [LibPersonality.Chan] = []
        for ch in mode.channels.sorted(by: { $0.offset < $1.offset }) {
            guard let param = EosCompat.expected[ch.attribute]?.first else { continue }
            let offs = ch.bytes >= 2 ? [ch.offset, ch.offset + 1] : [ch.offset]
            let top = ch.bytes >= 2 ? 65535 : 255
            var slots: [LibPersonality.Slot] = []
            if let wf = mode.wheelFunctions.first(where: { $0.attribute == ch.attribute && $0.offset == ch.offset }) {
                for (k, s) in wf.sets.enumerated() {
                    let lo = min(s.dmxFrom, s.dmxTo), hi = max(s.dmxFrom, s.dmxTo)
                    slots.append(.init(from: s.dmxFrom, to: s.dmxTo, home: (lo + hi + 1) / 2, lo: Double(k) + 0.5, hi: Double(k) + 1.4999, label: s.name))
                }
            } else if let rf = mode.rangeFunctions.first(where: { $0.attribute == ch.attribute && $0.offset == ch.offset }) {
                let scale = Double(top) / Double(max(rf.dmxMax, 1))
                let isAngle = ["Zoom", "Pan", "Tilt"].contains(ch.attribute) || ch.attribute.hasSuffix("Rot")
                let lo = isAngle ? rf.physFrom : 0, hi = isAngle ? rf.physTo : 100
                slots.append(.init(from: Int((Double(rf.dmxFrom) * scale).rounded()), to: Int((Double(rf.dmxTo) * scale).rounded()),
                                   home: 0, lo: lo, hi: hi, label: isAngle ? "\(String(format: "%g", lo)) to \(String(format: "%g", hi)) D" : "%"))
            }
            chans.append(.init(param: param, offsets: offs, home: 0, slots: slots))
        }
        return chans.isEmpty ? nil : LibPersonality(entry: entry, channels: chans)
    }
}


extension PersonalityBuilder {
    private static let attributeFor: [Int: String] = [
        1: "Dimmer", 2: "Pan", 3: "Tilt", 204: "Shutter1", 9: "ColorSub_C", 10: "ColorSub_M", 11: "ColorSub_Y", 61: "CTO", 59: "CTB", 1719: "CTC", 10562: "Tint",
        79: "Zoom", 73: "Iris", 78: "Focus1", 76: "Frost1", 212: "Blade1A", 211: "Blade1Rot", 214: "Blade2A", 213: "Blade2Rot",
        216: "Blade3A", 215: "Blade3Rot", 218: "Blade4A", 217: "Blade4Rot", 220: "ShaperRot",
    ]
    private static let wheelFor: [Int: String] = [199: "Color1", 200: "Gobo1", 219: "Gobo2", 230: "AnimationWheel"]

    /// Parameters that already have their own palettes (dimmer, colour mixing, zoom, framing...) or none at all.
    private static var covered: Set<Int> { Set(attributeFor.keys).subtracting([204]).union([1, 2, 3, 207]) }

    /// The library's other ranges: extra wheel bands, spins, random speeds, effect macros. Offered to the user, not ticked.
    static func extras(_ p: LibPersonality) -> [ExtraRange] {
        var out: [ExtraRange] = []
        for e in p.extras ?? [] {
            if covered.contains(e.param) { continue }
            let isWheel = wheelFor[e.param] != nil
            if isWheel {
                if e.firstState { continue }                                   // already a normal wheel slot
                if [200, 219].contains(e.param), e.label.lowercased().hasPrefix("gobo ") { continue }   // the rotate / shake bands are listed with the gobos
            } else if e.firstState && e.onlyRange && e.lo != e.hi { continue }   // a single sweep is already stepped like zoom
            if e.label.lowercased().contains("no feature") || e.label.isEmpty && e.from == e.to { continue }
            var x = ExtraRange(param: e.param, offset: e.offset, bytes: e.bytes, band: e.band, label: e.label, from: e.from, to: e.to, lo: e.lo, hi: e.hi, firstState: e.firstState, onlyRange: e.onlyRange)
            // A numbered wheel slot ("color 3") takes the real name, colour or picture.
            if isWheel, let def = p.wheelDefs?[e.param].flatMap({ EosWheelLibrary.wheels[$0] }) {
                let words = e.label.split(separator: " ")
                if words.count == 2, ["color", "colour", "gobo"].contains(words[0].lowercased()), let n = Int(words[1]), n >= 1, n <= def.contents.count {
                    let dc = def.contents[n - 1]
                    if let g = EosWheelLibrary.gels[dc] { x.slotName = g.name.capitalized; x.rgb = [g.r / 255, g.g / 255, g.b / 255] }
                    else if let o = EosWheelLibrary.gobos[dc] { x.slotName = o.name.capitalized; x.media = "eos:" + dc }
                }
            }
            out.append(x)
        }
        return out
    }

    /// A fixture profile built from an Eos library personality, so a fixture can be added without a GDTF file.
    /// It carries the wheels and ranges the console knows, so palettes can be made from it like any other fixture.
    /// Colour mixing the way the light does it. Cyan, magenta and yellow together are subtractive (CMY flags); otherwise every colour
    /// control is an LED emitter (a Lustr's Cyan is an LED, not a flag).
    private static let emitterAttr: [Int: String] = [
        9: "ColorAdd_C", 12: "ColorAdd_R", 13: "ColorAdd_G", 14: "ColorAdd_B", 48: "ColorAdd_A", 50: "ColorAdd_I", 51: "ColorAdd_W",
        52: "ColorAdd_CW", 53: "ColorAdd_WW", 20675: "ColorAdd_GY", 63255: "ColorAdd_DR",
    ]
    private static let emitterName: [String: String] = [
        "ColorAdd_C": "Cyan", "ColorAdd_R": "Red", "ColorAdd_G": "Green", "ColorAdd_B": "Blue", "ColorAdd_A": "Amber", "ColorAdd_I": "Indigo",
        "ColorAdd_W": "White", "ColorAdd_CW": "Cool White", "ColorAdd_WW": "Warm White", "ColorAdd_GY": "Lime", "ColorAdd_DR": "Deep Red",
    ]

    static func toFixture(_ p: LibPersonality) -> Fixture {
        var mode = Mode(name: p.entry.mode.isEmpty ? "Default" : p.entry.mode)
        var wheels: [String: [Slot]] = [:]
        let ids = Set(p.channels.map(\.param))
        let subtractive = [9, 10, 11].allSatisfy(ids.contains)
        func colourAttr(_ param: Int) -> String? {
            if subtractive { return attributeFor[param] }
            if [10, 11].contains(param) { return nil }
            return emitterAttr[param] ?? attributeFor[param]
        }
        for c in p.channels.sorted(by: { ($0.offsets.min() ?? 0) < ($1.offsets.min() ?? 0) }) {
            guard let off = c.offsets.min() else { continue }
            let bytes = c.offsets.count, top = bytes >= 2 ? 65535 : 255
            var attr = colourAttr(c.param) ?? "Unknown\(c.param)"
            if let w = wheelFor[c.param] {
                attr = w
                var slots: [Slot] = [], sets: [SlotSet] = []
                let def = p.wheelDefs?[c.param].flatMap { EosWheelLibrary.wheels[$0] }
                for (k, s) in c.slots.enumerated() {
                    var name = s.label.capitalized
                    var slot = Slot(index: k + 1, name: name)
                    // "color_3" is the third colour on the wheel the library describes: take its real name, colour or picture.
                    if let def, let n = s.label.split(whereSeparator: { $0 == " " || $0 == "_" }).last.flatMap({ Int($0) }), n >= 1, n <= def.contents.count {
                        let dc = def.contents[n - 1]
                        if let g = EosWheelLibrary.gels[dc] {
                            name = g.name.capitalized; slot.rgb = [g.r / 255, g.g / 255, g.b / 255]
                        } else if let o = EosWheelLibrary.gobos[dc] {
                            name = o.name.capitalized; slot.media = "eos:" + dc
                        }
                        slot.name = name
                    }
                    if let band = s.band { name += " " + band.capitalized; slot.name = name }
                    // "slot 0" is the wheel's first position again (open), reached from the other end of the range.
                    if k > 0, s.label.lowercased().replacingOccurrences(of: "_", with: " ") == "slot 0", let first = slots.first {
                        name = first.name + " 2"; slot = Slot(index: k + 1, name: name); slot.rgb = first.rgb ?? (first.name == "Open" ? [1, 1, 1] : nil); slot.x = first.x; slot.y = first.y; slot.media = first.media
                    }
                    slots.append(slot)
                    sets.append(SlotSet(name: name, slotIndex: k + 1, dmxFrom: min(s.from, s.to), dmxTo: max(s.from, s.to)))
                }
                wheels[w] = slots
                mode.wheelFunctions.append(WheelFunction(attribute: w, wheel: w, dmxMax: top, sets: sets, offset: off))
            } else if colourAttr(c.param) == nil, c.slots.count == 1, let s = c.slots.first, !s.label.lowercased().contains("no feature"), s.lo != s.hi {
                // A single sweep (rotation, index): stepped like zoom, labelled by what it does.
                let names: [Int: String] = [206: "Gobo 1 Index", 221: "Gobo 2 Index", 233: "Animation Rotation", 9710: "Effect Rotation 1", 13205: "Effect Rotation 2"]
                mode.rangeFunctions.append(RangeFunction(attribute: "Spin\(c.param)", name: names[c.param] ?? "Parameter \(c.param)", dmxMax: top, physFrom: s.lo, physTo: s.hi, offset: off,
                                                         dmxFrom: s.from, dmxTo: s.to))
            } else if colourAttr(c.param) != nil {
                if let n = emitterName[attr] { mode.emitterFunctions.append(EmitterFunction(attribute: attr, emitter: n, name: n)) }
                let s = c.slots.first
                mode.rangeFunctions.append(RangeFunction(attribute: attr, name: attr, dmxMax: top, physFrom: s?.lo ?? 0, physTo: s?.hi ?? 100, offset: off,
                                                         dmxFrom: s?.from ?? 0, dmxTo: s?.to ?? top))
            }
            mode.channels.append(GChannel(offset: off, bytes: bytes, attribute: attr))
        }
        mode.extras = extras(p)
        return Fixture(name: p.entry.title, manufacturer: "", wheels: wheels, modes: [mode])
    }
}
