import Foundation

enum PaletteGenerator {
    // GDTF attribute -> Eos parameter name. Names are a best guess; adjust here if the console differs.
    static let colorAttrs = ["Color1": "Color_Wheel_1", "Color2": "Color_Wheel_2", "Color3": "Color_Wheel_3"]
    static let gobo = ["Gobo1": "Gobo_Wheel_1", "Gobo2": "Gobo_Wheel_2", "Gobo3": "Gobo_Wheel_3"]
    static let cmy = ["ColorSub_C": "Cyan", "ColorSub_M": "Magenta", "ColorSub_Y": "Yellow"]
    static let cmyMixes: [(String, Double, Double, Double)] = [
        ("Cyan", 1, 0, 0), ("Magenta", 0, 1, 0), ("Yellow", 0, 0, 1),
        ("Red", 0, 1, 1), ("Green", 1, 0, 1), ("Blue", 1, 1, 0)]
    static let continuousColor = ["CTO": "CTO", "CTB": "CTB", "CTC": "CTC", "Tint": "Tint"]
    static let rangeAttrs = ["Zoom": "Zoom", "Iris": "Iris", "Frost1": "Frost",
                             "Focus1": "Focus", "Focus2": "Focus", "Focus3": "Focus"]

    static func r2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    static func generate(_ fx: Fixture, mode modeName: String?, step: Double, steps: [String: Double] = [:], boxRotate: Double = 50, fixtureIndex fi: Int = 0) -> [Palette] {
        func st(_ k: String) -> Double { steps[k] ?? step }
        guard let mode = fx.modes.first(where: { $0.name == modeName }) ?? fx.modes.first else { return [] }
        var out: [Palette] = []

        for wf in mode.wheelFunctions {
            let type: PaletteType, param: String, group: String
            if let p = colorAttrs[wf.attribute] {
                type = .color; param = p
                group = wf.attribute == "Color1" ? "Color Wheel" : "Color Wheel \(wf.attribute.suffix(1))"
            } else if let p = gobo[wf.attribute] {
                type = .beam; param = p; group = "Gobo Wheel \(wf.attribute.suffix(1))"
            } else if wf.attribute == "AnimationWheel" {
                type = .beam; param = "Animation_Wheel"; group = "Animation Wheel"
            } else { continue }
            let slots = fx.wheels[wf.wheel] ?? []
            for cs in wf.sets {
                guard let idx = cs.slotIndex else { continue }
                let slot = (1...max(slots.count, 1)).contains(idx) && idx <= slots.count ? slots[idx - 1] : nil
                let label = !cs.name.isEmpty ? cs.name : (slot?.name ?? "Slot \(idx)")
                let pct = r2(Double(cs.dmxFrom + cs.dmxTo) / 2 / Double(wf.dmxMax) * 100)
                var thumb: Thumb?
                if type == .color, let c = slot?.rgb, c.count == 3 { thumb = .rgb(c[0], c[1], c[2]) }
                else if type == .color, let x = slot?.x, let y = slot?.y { let c = Imaging.xyToRGB(x: x, y: y); thumb = .rgb(c.0, c.1, c.2) }
                if type == .beam, let m = slot?.media { thumb = .gobo("\(fi):\(m)") }
                out.append(Palette(type: type, label: label, values: [ParamValue(param: param, value: pct, unit: "percent", fixture: fi)], group: group, thumb: thumb))
            }
        }

        out += cmyPalettes(mode, fi)
        out += emitterMixes(fx, mode: mode, fi)
        out += continuousPalettes(mode, steps: steps, step: step, fi)
        out += shutterPalettes(mode, step: step, steps: steps, boxRotate: boxRotate, fi)

        var seen = Set<String>()
        for rf in mode.rangeFunctions {
            guard let param = rangeAttrs[rf.attribute], !seen.contains(rf.attribute) else { continue }
            seen.insert(rf.attribute)
            guard st(param) > 0 else { continue }
            let n = max(Int((100 / st(param)).rounded()), 1)
            for i in 0...n {
                let frac = Double(i) / Double(n)
                let label = "\(param) \(g(r2(frac * 100)))%"
                // Positions are stored as a fraction of the channel's DMX travel (`dmx`), so the export can convert them into
                // whatever range the console's own personality uses. Zoom steps run narrowest (0%) to widest (100%) so
                // different fixtures line up; other ranges step along the DMX travel.
                let lo = min(rf.physFrom, rf.physTo), hi = max(rf.physFrom, rf.physTo)
                let phys = rf.attribute == "Zoom" ? lo + frac * (hi - lo) : rf.physFrom + frac * (rf.physTo - rf.physFrom)
                let t = (phys - rf.physFrom) / (rf.physTo - rf.physFrom)
                let span = Double(rf.dmxTo - rf.dmxFrom) / Double(max(rf.dmxMax, 1))
                let dmx = Double(rf.dmxFrom) / Double(max(rf.dmxMax, 1)) + t * span
                let pv = ParamValue(param: param, value: r2(frac * 100), unit: "percent", fixture: fi,
                                    dmx: min(max(dmx, 0), 1), offset: rf.offset, attribute: rf.attribute,
                                    fallback: rf.attribute == "Zoom" ? r2(phys) : r2(dmx * 100))
                out.append(Palette(type: .beam, label: label, values: [pv], group: param))
            }
        }
        out += extraPalettes(mode, step: st("Other Sweeps"), steps: steps, fi)
        out += strobePalettes(mode, steps: steps, step: step, fi)

        // Rotation and index sweeps (Eos library fixtures): stepped from one end to the other, signed when the sweep goes both ways.
        for rf in mode.rangeFunctions where rf.attribute.hasPrefix("Spin") {
            let rs = steps[rf.name] ?? st("Rotation")
            guard rs > 0 else { continue }
            let n = max(Int((100 / rs).rounded()), 1)
            let lo = min(rf.physFrom, rf.physTo), hi = max(rf.physFrom, rf.physTo)
            let ends = percentEnds(lo, hi)
            for i in 0...n {
                let frac = Double(i) / Double(n)
                let shown = ends.0 + frac * (ends.1 - ends.0)
                let label = "\(rf.name) \(lo < 0 && shown > 0 ? "+" : "")\(g(r2(shown)))%"
                let m = Double(max(rf.dmxMax, 1))
                let dmx = min(max(Double(rf.dmxFrom) / m + frac * Double(rf.dmxTo - rf.dmxFrom) / m, 0), 1)
                let pv = ParamValue(param: rf.name.replacingOccurrences(of: " ", with: "_"), value: r2(frac * 100), unit: "percent", fixture: fi,
                                    dmx: dmx, offset: rf.offset, attribute: rf.attribute, fallback: r2(dmx * 100))
                out.append(Palette(type: .beam, label: label, values: [pv], group: rf.name))
            }
        }
        // Some profiles repeat a wheel function (e.g. Color1 twice); keep the first of each label.
        var keys = Set<String>()
        return out.filter { keys.insert($0.key).inserted }
    }

    /// Framing shutters. GDTF Blade1A..Blade4A are the blade positions (thrust), Blade1Rot..Blade4Rot the blade angles and ShaperRot the
    /// whole frame assembly; Eos calls them Frame_Thrust_A..D, Frame_Angle_A..D and Frame_Assembly. Positions are stored as a fraction of
    /// each channel's DMX travel, so 0% is frames out and 100% fully in, whatever the fixture's physical units.
    static func shutterPalettes(_ mode: Mode, step: Double, steps: [String: Double] = [:], boxRotate: Double, _ fi: Int) -> [Palette] {
        let letters = ["A", "B", "C", "D"]
        func rf(_ attr: String) -> RangeFunction? { mode.rangeFunctions.first { $0.attribute == attr } }
        func dmx(_ r: RangeFunction, _ t: Double) -> Double {
            let m = Double(max(r.dmxMax, 1))
            return min(max(Double(r.dmxFrom) / m + t * Double(r.dmxTo - r.dmxFrom) / m, 0), 1)
        }
        func pv(_ param: String, _ r: RangeFunction, _ t: Double) -> ParamValue {
            let d = dmx(r, t)
            return ParamValue(param: param, value: r2(d * 100), unit: "percent", fixture: fi, dmx: d, offset: r.offset, attribute: r.attribute, fallback: r2(d * 100))
        }
        let thrust = (1...4).compactMap { n in rf("Blade\(n)A").map { (letters[n - 1], $0) } }
        guard !thrust.isEmpty else { return [] }
        let angles = (1...4).compactMap { n in rf("Blade\(n)Rot").map { (letters[n - 1], $0) } }
        let shaper = rf("ShaperRot")
        /// A box: every blade in by `frac`, blade angles square, assembly at `rot` (0...1 along its travel; 0.5 = centre).
        func box(_ frac: Double, rot: Double = 0.5) -> [ParamValue] {
            thrust.map { pv("Frame_Thrust_\($0.0)", $0.1, frac) }
                + angles.map { pv("Frame_Angle_\($0.0)", $0.1, 0.5) }
                + (shaper.map { [pv("Frame_Assembly", $0, rot)] } ?? [])
        }
        var out = [Palette(type: .beam, label: "Frames out", values: box(0), group: "Shutters", note: "All blades out, angles square, frame assembly centered.")]
        let bs = steps["Shutter Box"] ?? step
        let n = max(Int((100 / max(bs, 1)).rounded()), 1)
        for i in 1...n where bs > 0 {
            let f = Double(i) / Double(n)
            out.append(Palette(type: .beam, label: "Box \(g(r2(f * 100)))%", values: box(f), group: "Shutters",
                               note: "All four blades in by \(g(r2(f * 100)))% of their travel (100% = fully in)."))
        }
        if let s = shaper, (steps["Shutter Rotation"] ?? step) > 0 {
            let size = min(max(boxRotate / 100, 0), 1)
            let n = max(Int((100 / (steps["Shutter Rotation"] ?? step)).rounded()), 1)
            for i in 0...n {
                // Steps run along the DMX travel. Eos shows angles rising with DMX, whichever way the GDTF counts, so label them that way.
                let t = Double(i) / Double(n)
                let gdtfDeg = s.physFrom + t * (s.physTo - s.physFrom)
                let d = r2(s.physFrom <= s.physTo ? gdtfDeg : -gdtfDeg)
                let pct = r2((t * 2 - 1) * 100)   // -100% to +100% of the fixture's own rotation, so every fixture shares the same labels
                out.append(Palette(type: .beam, label: "Rotate \(pct > 0 ? "+" : "")\(g(pct))%", values: box(size, rot: t), group: "Shutter Rotation",
                                   note: "A \(g(r2(size * 100)))% box with the frame assembly turned to \(g(d))°."))
            }
        }
        return out
    }

    /// CMY flag filter data for a fixture mode, or nil when the fixture has no usable CMY system.
    static func cmyFlags(_ fx: Fixture, mode modeName: String?) -> [CMYSolver.V3]? {
        guard let mode = fx.modes.first(where: { $0.name == modeName }) ?? fx.modes.first else { return nil }
        func filter(_ attr: String, _ fallback: String) -> XYY? {
            let name = mode.rangeFunctions.first(where: { $0.attribute == attr })?.filter ?? fallback
            return fx.filters[name]
        }
        guard mode.rangeFunctions.contains(where: { $0.attribute == "ColorSub_C" }) else { return nil }
        // Fixtures taken from the Eos library have no GDTF filter data, so typical dichroic colours stand in (the Eos calibration replaces them when it exists).
        let c = filter("ColorSub_C", "Cyan") ?? XYY(x: 0.155, y: 0.230, Y: 35)
        let m = filter("ColorSub_M", "Magenta") ?? XYY(x: 0.360, y: 0.150, Y: 20)
        let y = filter("ColorSub_Y", "Yellow") ?? XYY(x: 0.450, y: 0.490, Y: 75)
        // The open beam's colour: first colour-wheel slot, else D65-ish white.
        var open = XYY(x: 0.3127, y: 0.329, Y: 100)
        if let slot = fx.wheels.values.first(where: { $0.first?.name == "Open" })?.first, let x = slot.x, let y = slot.y { open = XYY(x: x, y: y, Y: 100) }
        return CMYSolver.flags(cyan: c, magenta: m, yellow: y, open: open)
    }

    /// Primary / secondary colour palettes for additive fixtures (RGB, RGBW, ...). Shares the "Color Mixes" group and
    /// labels with the CMY version so a Viper and an LED fixture end up in the same palette.
    private static func emitterMixes(_ fx: Fixture, mode: Mode, _ fi: Int) -> [Palette] {
        guard case .emitters(let em)? = ColourSystems.detect(fx, mode: mode.name), mode.rangeFunctions.allSatisfy({ !CMYAttrs.contains($0.attribute) }) else { return [] }
        func has(_ p: String) -> Bool { em.contains { $0.param == p } }
        func mk(_ label: String, _ on: Set<String>, thumb: Thumb) -> Palette {
            var p = Palette(type: .color, label: label,
                    values: em.map { ParamValue(param: $0.param, value: on.contains($0.param) ? 100 : 0, unit: "percent", fixture: fi) },
                    group: "Color Mixes", thumb: thumb)
            p.native = on.count == 1 && has(on.first!)    // exactly one real emitter at full
            return p
        }
        var out: [Palette] = []
        if has("White") { out.append(mk("White", ["White"], thumb: .rgb(1, 1, 1))) }
        else { out.append(mk("White", Set(em.map(\.param)), thumb: .rgb(1, 1, 1))) }
        if has("Red") && has("Green") && has("Blue") {
            out += [mk("Red", ["Red"], thumb: .rgb(1, 0, 0)), mk("Green", ["Green"], thumb: .rgb(0, 1, 0)), mk("Blue", ["Blue"], thumb: .rgb(0, 0, 1)),
                    mk("Yellow", ["Red", "Green"], thumb: .rgb(1, 1, 0)), mk("Cyan", ["Green", "Blue"], thumb: .rgb(0, 1, 1)),
                    mk("Magenta", ["Red", "Blue"], thumb: .rgb(1, 0, 1))]
        }
        // Any other emitters (Amber, Lime, Indigo, Deep Red, ...) get their own palette too.
        let swatches: [String: Thumb] = ["Amber": .rgb(1, 0.75, 0), "Lime": .rgb(0.7, 1, 0), "Indigo": .rgb(0.3, 0, 1),
                                         "Deep Red": .rgb(0.7, 0, 0), "Warm White": .rgb(1, 0.85, 0.65), "Cool White": .rgb(0.85, 0.92, 1)]
        for e in em where !["Red", "Green", "Blue", "White"].contains(e.param) && !out.contains(where: { $0.label == e.param }) {
            out.append(mk(e.param, [e.param], thumb: swatches[e.param] ?? .rgb(1, 1, 1)))
        }
        return out
    }
    private static let CMYAttrs: Set<String> = ["ColorSub_C", "ColorSub_M", "ColorSub_Y"]

    /// One Color palette per gel, setting this fixture's own colour mixing (CMY flags or RGBW-style emitters).
    static func gelPalettes(_ gels: [Gel], fixture fx: Fixture, mode: String?, fixtureIndex fi: Int, calibration cal: CalRecord? = nil, match: ColourMatch = .brightest) -> [Palette] {
        guard let system = ColourSystems.detect(fx, mode: mode) else { return [] }
        func pct(_ v: Double) -> Double { (v * 1000).rounded() / 10 }
        var usedCal = false
        if let cal { switch system { case .cmy: usedCal = cal.kind == .cmy && !cal.parts.isEmpty; case .emitters(let em): usedCal = cal.kind == .emitters && em.allSatisfy { cal.emitters[$0.param] != nil } } }
        return gels.map { gel in
            let vals: [ParamValue], dxy: Double
            switch system {
            case .cmy(let flags):
                let c: (c: Double, m: Double, y: Double, d: Double)
                if let cal, cal.kind == .cmy, !cal.parts.isEmpty { let r = MeshSolver.solve(gel: gel, record: cal); c = (r.c, r.m, r.y, r.deltaXY) }
                else { let r = CMYSolver.solve(gel: gel, flags: flags); c = (r.c, r.m, r.y, r.deltaXY) }
                vals = [ParamValue(param: "Cyan", value: pct(c.c), unit: "percent", fixture: fi),
                        ParamValue(param: "Magenta", value: pct(c.m), unit: "percent", fixture: fi),
                        ParamValue(param: "Yellow", value: pct(c.y), unit: "percent", fixture: fi)]
                dxy = c.d
            case .emitters(var em):
                if let cal, cal.kind == .emitters, em.allSatisfy({ cal.emitters[$0.param] != nil }) {
                    for i in em.indices { let v = cal.emitters[em[i].param]!; em[i].X = v[0]; em[i].Y = v[1]; em[i].Z = v[2]; em[i].assumed = false; em[i].spectrum = cal.spectra[em[i].param] }
                }
                let r = AdditiveSolver.solve(gel: gel, emitters: em, match: match)
                vals = zip(em, r.levels).map { ParamValue(param: $0.param, value: pct($1), unit: "percent", fixture: fi) }
                dxy = r.deltaXY
            }
            let approx = dxy > 0.04
            var assumed = ""
            if case .emitters(let em) = system, em.contains(where: \.assumed) {
                assumed = "\nTypical LED colors assumed for: " + em.filter(\.assumed).map(\.param).joined(separator: ", ") + " (GDTF value missing or invalid)"
            }
            return Palette(type: .color, label: gel.title, values: vals, group: "Gels – \(gel.brand)",
                           thumb: .rgb(gel.r, gel.g, gel.b),
                           note: String(format: "Match error Δxy %.3f%@", dxy, approx ? " (outside what this fixture can reach: nearest match)" : "") + assumed + (usedCal ? "\nColor data: Eos calibration (\(cal!.name))" : "\nColor data: GDTF (not calibrated)"),
                           approx: approx, gelID: gel.id)
        }
    }

    /// Combines palettes from several fixtures: same group + label becomes ONE palette that sets every fixture.
    static func merge(_ perFixture: [[Palette]], names: [String] = []) -> [Palette] {
        var out: [Palette] = [], at: [String: Int] = [:]
        func media(_ p: Palette) -> String? {
            if case .gobo(let k)? = p.thumb { return String(k.drop { $0 != ":" }.dropFirst()) }
            return nil
        }
        for ps in perFixture {
            for var p in ps {
                // Same feature, same palette. Gobos with the same name but a different picture are different features: keep them apart.
                if p.group.hasPrefix("Gobo Wheel"), let i = at[p.key], p.label != "Open", media(out[i]) != media(p) {
                    let fi = p.values.first?.fixture ?? 0
                    p.label += " (\(names.indices.contains(fi) ? names[fi] : "Fixture \(fi + 1)"))"
                }
                if let i = at[p.key] {
                    out[i].values += p.values
                    if p.native { out[i].native = true }
                    if out[i].thumb == nil { out[i].thumb = p.thumb }
                } else {
                    at[p.key] = out.count
                    out.append(p)
                }
            }
        }
        return out
    }

    /// Everything else the Eos library offers for a fixture (extra wheel bands, spins, random speeds, effect macros).
    /// Offered unticked: the user decides which to keep.
    private static func extraPalettes(_ mode: Mode, step: Double, steps: [String: Double], _ fi: Int) -> [Palette] {
        var out: [Palette] = []
        var used: [String: Int] = [:]
        let wheelBase: [Int: (String, PaletteType)] = [199: ("Color Wheel", .color), 200: ("Gobo Wheel 1", .beam), 219: ("Gobo Wheel 2", .beam), 230: ("Animation Wheel", .beam)]
        func title(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).capitalized }
        func add(_ p: Palette) {
            var p = p
            let n = (used[p.key] ?? 0) + 1
            used[p.key] = n
            if n > 1 { p.label += " \(n)" }
            p.optional = true
            out.append(p)
        }
        for x in mode.extras {
            let pname = PersonalityBuilder.name(x.param)
            let scale = x.bytes >= 2 ? 65535.0 : 255.0
            let wheel = wheelBase[x.param]
            let type = wheel?.1 ?? .beam
            let words = x.label.lowercased().split(separator: " ")
            let slotLike = x.slotName != nil || (wheel != nil && words.count == 2 && ["color", "colour", "gobo"].contains(String(words[0])) && Int(words[1]) != nil)
            let group: String
            if let w = wheel { group = slotLike ? w.0 + (x.band.map { " " + title($0) } ?? "") : w.0 + " Modes" }
            else {
                let base = ["206": "Gobo 1", "221": "Gobo 2"][String(x.param)] ?? pname
                let bandName = x.band.map { ["rot": "Rotate"][$0.lowercased()] ?? title($0) }
                group = base + (bandName.map { " " + $0 } ?? "")
            }
            let param = pname.replacingOccurrences(of: " ", with: "_")
            var thumb: Thumb?
            if let c = x.rgb, c.count == 3 { thumb = .rgb(c[0], c[1], c[2]) }
            if let m = x.media { thumb = .gobo("\(fi):\(m)") }
            let lowLabel = x.label.lowercased()
            let sweep = x.lo != x.hi && !slotLike && !(Double(x.from) == x.lo && Double(x.to) == x.hi)
            if sweep {
                // A continuous range: stepped from one end to the other, like the other sweeps.
                var name = title(x.label.replacingOccurrences(of: #"\s*-?[\d.]+ to -?[\d.]+\s*(%|d|hz)?$"#, with: "", options: [.regularExpression, .caseInsensitive]))
                if name.lowercased() == "rot" { name = "Rotate" }
                let hz = lowLabel.hasSuffix("hz")
                let unit = hz ? " Hz" : "%"
                let key = x.param == 204 ? "Strobe" : group
                let es = steps[key] ?? step
                if es <= 0 { continue }
                let n = max(Int((100 / es).rounded()), 1)
                for i in 0...n {
                    let frac = Double(i) / Double(n)
                    let lo = min(x.lo, x.hi), hi = max(x.lo, x.hi)
                    let ends = hz ? (lo, hi) : percentEnds(lo, hi)
                    let shown = ends.0 + frac * (ends.1 - ends.0)
                    let dmx = min(max((Double(x.from) + frac * Double(x.to - x.from)) / scale, 0), 1)
                    let pv = ParamValue(param: param, value: r2(frac * 100), unit: "percent", fixture: fi, dmx: dmx, offset: x.offset, attribute: "Extra\(x.param)", fallback: r2(dmx * 100))
                    var sp = Palette(type: type, label: "\(name.isEmpty ? pname : name) \(lo < 0 && shown > 0 ? "+" : "")\(g(r2(shown)))\(unit)", values: [pv], group: group)
                    sp.sweepKey = key
                    add(sp)
                }
            } else {
                var label = x.slotName.map { $0 + (x.band.map { " " + title($0) } ?? "") } ?? title(x.label)
                if x.slotName == nil, slotLike, let b = x.band { label += " " + title(b) }
                if label.isEmpty { label = "\(pname) \(x.from)" }
                let dmx = min(max((Double(x.from) + Double(x.to)) / 2 / scale, 0), 1)
                let pv = ParamValue(param: param, value: r2(dmx * 100), unit: "percent", fixture: fi, dmx: dmx, offset: x.offset, attribute: "Extra\(x.param)", fallback: r2(dmx * 100))
                add(Palette(type: type, label: label, values: [pv], group: group, thumb: thumb))
            }
        }
        return out
    }

    /// GDTF shutter and strobe: Open and Closed from the plain shutter function, and each strobe function (Strobe, Strobe Random)
    /// stepped from slowest to fastest. Eos library fixtures get theirs from the personality's own bands instead.
    private static func strobePalettes(_ mode: Mode, steps: [String: Double], step: Double, _ fi: Int) -> [Palette] {
        guard !mode.extras.contains(where: { $0.param == 204 }) else { return [] }
        var out: [Palette] = []
        func pv(_ rf: RangeFunction, _ t: Double) -> ParamValue {
            let m = Double(max(rf.dmxMax, 1))
            let d = min(max(Double(rf.dmxFrom) / m + t * Double(rf.dmxTo - rf.dmxFrom) / m, 0), 1)
            return ParamValue(param: "Shutter_Strobe", value: r2(d * 100), unit: "percent", fixture: fi, dmx: d, offset: rf.offset, attribute: rf.attribute, fallback: r2(d * 100))
        }
        var seen = Set<String>()
        for rf in mode.rangeFunctions {
            let a = rf.attribute
            guard a.hasPrefix("Shutter"), !a.hasPrefix("ShutterRot"), seen.insert(a).inserted else { continue }
            if a.contains("Strobe") {
                let group = a.contains("Random") ? "Strobe Random" : "Strobe"
                let es = steps["Strobe"] ?? step
                guard es > 0 else { continue }
                let n = max(Int((100 / es).rounded()), 1)
                for i in 0...n {
                    let t = Double(i) / Double(n)
                    var p = Palette(type: .beam, label: "\(group) \(g(r2(t * 100)))%", values: [pv(rf, t)], group: group)
                    p.sweepKey = "Strobe"
                    out.append(p)
                }
            } else if a.dropFirst(7).allSatisfy(\.isNumber) {
                out.append(Palette(type: .beam, label: "Shutter Closed", values: [pv(rf, 0)], group: "Shutter State"))
                out.append(Palette(type: .beam, label: "Shutter Open", values: [pv(rf, 1)], group: "Shutter State"))
            }
        }
        return out
    }

    /// A sweep's end values as percentages of its travel, so rotations read the same on every fixture: -100% reverse ... +100% forward,
    /// or 0 ... 100% when it only goes one way.
    static func percentEnds(_ lo: Double, _ hi: Double) -> (Double, Double) {
        (lo < 0 ? -100 : 0, hi > 0 ? 100 : 0)
    }

    private static func cmyPalettes(_ mode: Mode, _ fi: Int) -> [Palette] {
        let have = Set(mode.rangeFunctions.map(\.attribute)).intersection(cmy.keys)
        guard !have.isEmpty else { return [] }
        func mk(_ label: String, _ c: Double, _ m: Double, _ y: Double, _ k: Double) -> Palette {
            let vals = zip(["ColorSub_C", "ColorSub_M", "ColorSub_Y"], [c, m, y]).compactMap { a, f -> ParamValue? in
                have.contains(a) ? ParamValue(param: cmy[a]!, value: r2(f * k * 100), unit: "percent", fixture: fi) : nil
            }
            return Palette(type: .color, label: label, values: vals, group: "Color Mixes", thumb: .rgb(1 - c * k, 1 - m * k, 1 - y * k))
        }
        var out = [mk("White", 0, 0, 0, 1)]
        for (k, suffix) in [(1.0, ""), (0.5, " (pastel)")] {
            for (name, c, m, y) in cmyMixes { out.append(mk(name + suffix, c, m, y, k)) }
        }
        return out
    }

    private static func continuousPalettes(_ mode: Mode, steps: [String: Double], step: Double, _ fi: Int) -> [Palette] {
        var out: [Palette] = [], seen = Set<String>()
        for rf in mode.rangeFunctions {
            guard let param = continuousColor[rf.attribute], !seen.contains(rf.attribute) else { continue }
            seen.insert(rf.attribute)
            let cs = steps[param] ?? step
            guard cs > 0 else { continue }
            let n = max(Int((100 / cs).rounded()), 1)
            for i in 0...n {
                let v = r2(Double(i) / Double(n) * 100)
                let t = v / 100
                let thumb: Thumb = param == "CTO" ? .rgb(1, 1 - 0.35 * t, 1 - 0.7 * t) : param == "CTB" ? .rgb(1 - 0.4 * t, 1 - 0.15 * t, 1) : .rgb(1 - 0.4 * t, 1, 1 - 0.4 * t)
                out.append(Palette(type: .color, label: "\(param) \(g(v))%", values: [ParamValue(param: param, value: v, unit: "percent", fixture: fi)], group: param, thumb: thumb))
            }
        }
        return out
    }

    /// Assigns palette numbers in order, separately for colour and beam.
    static func number(_ ps: [Palette], colorStart: Int, beamStart: Int) -> [Palette] {
        var next: [PaletteType: Int] = [.color: colorStart, .beam: beamStart]
        return ps.map { p in
            var q = p
            q.number = String(next[p.type]!)
            next[p.type]! += 1
            return q
        }
    }
}
