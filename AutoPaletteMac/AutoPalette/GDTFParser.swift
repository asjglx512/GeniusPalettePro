import Foundation

enum GDTFError: LocalizedError {
    case noFixtureType, xml(String)
    var errorDescription: String? {
        switch self {
        case .noFixtureType: return "No FixtureType found in the GDTF description."
        case .xml(let m): return "Could not read the GDTF description: \(m)"
        }
    }
}

enum GDTF {
    static func load(data: Data) throws -> Fixture {
        let xml = try ZipReader(data: data).read("description.xml")
        let p = Builder()
        let parser = XMLParser(data: xml)
        parser.delegate = p
        guard parser.parse() else { throw GDTFError.xml(parser.parserError?.localizedDescription ?? "unknown") }
        guard p.sawFixtureType else { throw GDTFError.noFixtureType }
        return p.build()
    }

    /// Wheel images (gobos etc.) keyed by MediaFileName, e.g. "gobo_1_1" -> PNG data.
    static func wheelImages(data: Data, names: [String]) -> [String: Data] {
        let zip = ZipReader(data: data)
        let found = zip.readAll(names.map { "wheels/\($0).png" })
        return Dictionary(uniqueKeysWithValues: found.map { (String($0.key.dropFirst(7).dropLast(4)), $0.value) })
    }

    static func thumbnail(data: Data) -> Data? { try? ZipReader(data: data).read("thumbnail.png") }

    /// GDTF DMX values look like "128/1" (value/bytes).
    static func dmx(_ s: String?) -> Int {
        guard let s, let head = s.split(separator: "/").first else { return 0 }
        return Int(head) ?? 0
    }

    private struct RawCF { var attrs: [String: String]; var sets: [[String: String]] = [] }
    private struct RawLC { var dmxMax: Int; var attribute: String; var offset = 0; var bytes = 1; var cfs: [RawCF] = [] }
    private struct RawMode { var name: String; var channels: [RawLC] = [] }

    private final class Builder: NSObject, XMLParserDelegate {
        var sawFixtureType = false
        var name = "", manufacturer = ""
        var wheels: [String: [Slot]] = [:]
        var filters: [String: XYY] = [:]
        var emitters: [String: XYY] = [:]
        var currentWheel: String?
        var rawModes: [RawMode] = []
        var channelMax = 255, channelOffset = 0, channelBytes = 1
        var lc: RawLC?

        func parser(_ parser: XMLParser, didStartElement el: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String] = [:]) {
            switch el {
            case "FixtureType" where !sawFixtureType:
                sawFixtureType = true
                name = a["Name"] ?? ""; manufacturer = a["Manufacturer"] ?? ""
            case "Wheel":
                currentWheel = a["Name"] ?? ""
                wheels[currentWheel!] = []
            case "Slot":
                if let w = currentWheel {
                    let i = wheels[w]!.count + 1
                    var slot = Slot(index: i, name: a["Name"] ?? "Slot \(i)")
                    if let m = a["MediaFileName"], !m.isEmpty { slot.media = m }
                    if let c = a["Color"]?.split(separator: ",").compactMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), c.count >= 2 { slot.x = c[0]; slot.y = c[1] }
                    wheels[w]!.append(slot)
                }
            case "Filter", "Emitter":
                if let n = a["Name"], let c = a["Color"]?.split(separator: ",").compactMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), c.count >= 3 {
                    if el == "Filter" { filters[n] = XYY(x: c[0], y: c[1], Y: c[2]) } else { emitters[n] = XYY(x: c[0], y: c[1], Y: c[2]) }
                }
            case "DMXMode":
                rawModes.append(RawMode(name: a["Name"] ?? ""))
            case "DMXChannel":
                let offsets = (a["Offset"] ?? "").split(separator: ",").filter { Int($0.trimmingCharacters(in: .whitespaces)) != nil }
                var m = 1
                for _ in 0..<max(offsets.count, 1) { m *= 256 }
                channelMax = m - 1
                channelOffset = offsets.first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
                channelBytes = max(offsets.count, 1)
            case "LogicalChannel":
                lc = RawLC(dmxMax: channelMax, attribute: a["Attribute"] ?? "", offset: channelOffset, bytes: channelBytes)
            case "ChannelFunction":
                lc?.cfs.append(RawCF(attrs: a))
            case "ChannelSet":
                if lc != nil, !(lc!.cfs.isEmpty) { lc!.cfs[lc!.cfs.count - 1].sets.append(a) }
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
            switch el {
            case "Wheel": currentWheel = nil
            case "LogicalChannel":
                if let l = lc, !rawModes.isEmpty { rawModes[rawModes.count - 1].channels.append(l) }
                lc = nil
            default: break
            }
        }

        func build() -> Fixture {
            var modes: [Mode] = []
            for rm in rawModes {
                var mode = Mode(name: rm.name)
                for ch in rm.channels {
                    if ch.offset > 0 { mode.channels.append(GChannel(offset: ch.offset, bytes: ch.bytes, attribute: ch.attribute)) }
                    let starts = ch.cfs.map { GDTF.dmx($0.attrs["DMXFrom"]) }.sorted()
                    for cf in ch.cfs {
                        let attr = cf.attrs["Attribute"] ?? ch.attribute
                        let from = GDTF.dmx(cf.attrs["DMXFrom"])
                        let fnEnd = (starts.first(where: { $0 > from }).map { $0 - 1 }) ?? ch.dmxMax
                        if attr.hasPrefix("ColorAdd_"), cf.attrs["Wheel"] == nil {
                            if !mode.emitterFunctions.contains(where: { $0.attribute == attr }) {
                                mode.emitterFunctions.append(EmitterFunction(attribute: attr, emitter: cf.attrs["Emitter"], name: cf.attrs["Name"]))
                            }
                        } else if let wheel = cf.attrs["Wheel"], wheels[wheel] != nil {
                            var sets = cf.sets.map { s -> SlotSet in
                                SlotSet(name: s["Name"] ?? "", slotIndex: s["WheelSlotIndex"].flatMap { Int($0) },
                                        dmxFrom: GDTF.dmx(s["DMXFrom"]), dmxTo: 0)
                            }
                            for i in 0..<max(sets.count - 1, 0) { sets[i].dmxTo = sets[i + 1].dmxFrom - 1 }
                            if !sets.isEmpty { sets[sets.count - 1].dmxTo = fnEnd }
                            mode.wheelFunctions.append(WheelFunction(attribute: attr, wheel: wheel, dmxMax: ch.dmxMax, sets: sets, offset: ch.offset))
                        } else if let pf = cf.attrs["PhysicalFrom"].flatMap(Double.init),
                                  let pt = cf.attrs["PhysicalTo"].flatMap(Double.init), pf != pt {
                            mode.rangeFunctions.append(RangeFunction(attribute: attr, name: cf.attrs["Name"] ?? attr,
                                                                    dmxMax: ch.dmxMax, physFrom: pf, physTo: pt, filter: cf.attrs["Filter"],
                                                                    offset: ch.offset, dmxFrom: from, dmxTo: fnEnd))
                        }
                    }
                }
                modes.append(mode)
            }
            return Fixture(name: name, manufacturer: manufacturer, wheels: wheels, modes: modes, emitters: emitters, filters: filters)
        }
    }
}
