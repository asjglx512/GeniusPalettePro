import SwiftUI
import UniformTypeIdentifiers

/// One cue in a rig check list.
struct RigStep: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: String            // "palette", "preset" or "focus"
    var slot: String? = nil     // Palette.slot for palette steps
    var preset: Int? = nil      // preset number for preset steps
    var group = ""
    var label: String
    var enabled = true
    var time = 3.0              // fade time, seconds
    var follow = 0.0            // auto-follow, seconds (0 = manual GO)
    var note: String? = nil     // short cue note: what the operator should see
    // Separate times per column. Older cues have only `time`, which each column falls back to.
    var tUp: Double? = nil, tDown: Double? = nil, tFocus: Double? = nil, tColor: Double? = nil, tBeam: Double? = nil
    var up: Double { get { tUp ?? time } set { tUp = newValue } }
    var down: Double { get { tDown ?? time } set { tDown = newValue } }
    var focusT: Double { get { tFocus ?? time } set { tFocus = newValue } }
    var colorT: Double { get { tColor ?? time } set { tColor = newValue } }
    var beamT: Double { get { tBeam ?? time } set { tBeam = newValue } }
    /// Sets every column to one time.
    mutating func setAll(_ v: Double) { time = v; tUp = v; tDown = v; tFocus = v; tColor = v; tBeam = v }
    /// The longest column: how long the cue takes to finish.
    var duration: Double { max(up, down, focusT, colorT, beamT) }
}

/// The rig check for one fixture type: its own cue list.
/// How a cue goes after the one before it: Follow counts from its start, Hang from the end of its fade, Manual waits for GO.
enum LinkMode: Int, CaseIterable { case follow, manual, hang
    var title: String { switch self { case .follow: return "Follow"; case .manual: return "Manual"; case .hang: return "Hang" } }
}

struct RigType: Identifiable, Codable {
    var id: String              // fixture id
    var channels = ""           // real channels of this type, e.g. "1-50, 61"
    var list = 101
    var firstCue = 1
    var fromCompletion = false  // follow counts from the end of the previous cue (Hang) instead of its start
    var manual: Bool? = nil     // no follow or hang on any cue: every cue is a manual GO
    var linkMode: LinkMode {
        get { manual == true ? .manual : (fromCompletion ? .hang : .follow) }
        set {
            manual = newValue == .manual ? true : nil
            if newValue == .manual { for k in steps.indices { steps[k].follow = 0 } } else { fromCompletion = newValue == .hang }
        }
    }
    var fullStart: Bool? = nil  // nil means on: cue 1 brings the lights to full
    var startsFull: Bool { get { fullStart ?? true } set { fullStart = newValue } }
    var releaseAtEnd: Bool? = nil  // nil means off: a last cue releases everything the list set
    var releases: Bool { get { releaseAtEnd ?? false } set { releaseAtEnd = newValue ? true : nil } }
    var steps: [RigStep] = []

    var channelList: [Int] {
        var out: [Int] = []
        for part in channels.split(whereSeparator: { ",; ".contains($0) }) {
            let b = part.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if b.count == 2, b[0] <= b[1] { out += Array(b[0]...b[1]) } else if b.count == 1 { out.append(b[0]) }
        }
        return Array(Set(out)).sorted()
    }
}

/// A reference to a preset on the console (home, line up, stage ...). The app never sets positions: the operator records the preset on the console, this only points a cue at it.
struct RigPreset: Identifiable, Codable, Equatable {
    var id = UUID()
    var number: Int
    var label: String
    var focus: Bool? = nil      // legacy flag: a focus palette
    var group: String? = nil    // "intensity", "colour" or "beam" reference palettes; nil with focus nil means a preset
    var cat: String { focus == true ? "focus" : (group ?? "preset") }
    static func cat(of k: ArchiveKind) -> String {
        switch k { case .focus: return "focus"; case .color: return "colour"; case .beam: return "beam"; case .intensity: return "intensity"; default: return "preset" }
    }
}

/// What travels between windows when palettes or presets are dragged into the rig check.
enum RigDrag {
    static let palettes = "autopalette-rig:"
    static let preset = "autopalette-preset:"
    static let focus = "autopalette-focus:"
    static let ref = "autopalette-ref:"
    static func payload(slots: [String]) -> String { palettes + slots.joined(separator: "\u{1}") }
    static func payload(preset: RigPreset) -> String { ref + "\(preset.cat)\u{1}\(preset.number)\u{1}\(preset.label)" }
}

private func secs(_ v: Double) -> String { v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v) }

@MainActor
final class RigCheckModel: ObservableObject {
    @Published var types: [String: RigType] = [:] { didSet { persist() } }
    @Published var presets: [RigPreset] = [] { didSet { persist() } }
    @Published var selected: String?
    /// The fixture highlighted in the sidebar while Rig Check is open; nil means the whole show, whatever type tab is showing.
    @Published var sidebarPick: String?
    /// Palette tiles picked (command-click or shift-click) to drag into the cue grid together.
    @Published var pick: Set<String> = []
    var pickAnchor: String?
    /// One cue list for the whole show instead of a list per fixture type: each type's cues follow the last one's.
    @Published var oneList = UserDefaults.standard.object(forKey: "rigcheck.one") as? Bool ?? false { didSet { UserDefaults.standard.set(oneList, forKey: "rigcheck.one") } }
    @Published var linkLists = UserDefaults.standard.object(forKey: "rigcheck.link") as? Bool ?? true { didSet { UserDefaults.standard.set(linkLists, forKey: "rigcheck.link") } }

    init() {
        if let d = UserDefaults.standard.data(forKey: "rigcheck.v2.types"), let t = try? JSONDecoder().decode([String: RigType].self, from: d) { types = KeyMigration.steps(t) }
        if let d = UserDefaults.standard.data(forKey: "rigcheck.v2.presets") {
            if let p = try? JSONDecoder().decode([RigPreset].self, from: d) { presets = p }
            else { UserDefaults.standard.set(d, forKey: "rigcheck.v2.presets.unreadable") }   // never let a failed read be overwritten
        }
        // Earlier builds seeded starter cards; clear those once. Cards are added by hand now.
        if !UserDefaults.standard.bool(forKey: "rigcheck.unseeded2") {
            UserDefaults.standard.set(true, forKey: "rigcheck.unseeded2")
            let starters: [String: Set<String>] = [
                "preset": ["HOME", "LINE UP", "STAGE"],
                "focus": Set((1...12).map { "STAGE \($0)" }),
                "intensity": ["OUT", "25%", "50%", "75%", "FULL"],
                "beam": ["OPEN", "FROST 50%", "FROST FULL", "ZOOM WIDE", "ZOOM TIGHT"]]
            presets.removeAll { starters[$0.cat]?.contains($0.label) == true }
        }
    }
    private func persist() {
        if let d = try? JSONEncoder().encode(types) { UserDefaults.standard.set(d, forKey: "rigcheck.v2.types") }
        if let d = try? JSONEncoder().encode(presets) { UserDefaults.standard.set(d, forKey: "rigcheck.v2.presets") }
    }

    /// Order of checks, the way an operator would walk the rig.
    static func rank(_ group: String) -> Int {
        let g = group.lowercased()
        if g.contains("colour") || g.contains("color") || g.contains("cto") || g.contains("ctb") || g.contains("gel") || g.contains("tint") { return 1 }
        if g.contains("shutter") || g.contains("frame") || g.contains("blade") { return 2 }
        if g.contains("gobo") { return 3 }
        if g.contains("zoom") { return 4 }
        if g.contains("iris") { return 5 }
        if g.contains("frost") || g.contains("diffusion") { return 6 }
        if g.contains("focus") || g.contains("edge") { return 7 }
        return 8
    }

    /// Steps for palettes in a sensible walking order (colour, shutters, gobos, zoom, iris, frost, focus).
    func suggestedSteps(for index: Int, in m: AppModel) -> [RigStep] {
        var steps: [RigStep] = []
        let mine = m.selected.filter { p in p.gelID == nil && p.values.contains { $0.fixture == index } }
        var order: [String] = [], byGroup: [String: [Palette]] = [:]
        for p in mine { if byGroup[p.group] == nil { order.append(p.group) }; byGroup[p.group, default: []].append(p) }
        let sorted = order.enumerated().sorted { (Self.rank($0.element), $0.offset) < (Self.rank($1.element), $1.offset) }.map(\.element)
        for g in sorted {
            let ps = byGroup[g]!
            let ranged = ps.count >= 6 && ps.contains { $0.label.contains("%") }
            for (k, p) in ps.enumerated() where !ranged || k % 5 == 0 || k == ps.count - 1 {   // ranges: 0, 50, 100%
                steps.append(RigStep(kind: "palette", slot: p.slot, group: g, label: "\(g.uppercased()): \(p.label)", time: 2))
            }
        }
        return steps
    }

    /// Adds what was dragged in. Returns a note when something couldn't be used.
    @discardableResult
    func drop(_ text: String, into id: String, index: Int, at position: Int?, in m: AppModel) -> String? {
        var new: [RigStep] = []
        var note: String?
        if text.hasPrefix(RigDrag.ref) {
            let parts = text.dropFirst(RigDrag.ref.count).split(separator: "\u{1}", omittingEmptySubsequences: false)
            if parts.count >= 2, let n = Int(parts[1]) {
                let cat = String(parts[0])
                let name = parts.count > 2 && !parts[2].isEmpty ? String(parts[2]) : "\(cat.uppercased()) \(n)"
                new.append(RigStep(kind: cat, preset: n, group: cat.capitalized, label: name, time: 3))
            }
        } else if text.hasPrefix(RigDrag.focus) {
            let parts = text.dropFirst(RigDrag.focus.count).split(separator: "\u{1}", omittingEmptySubsequences: false)
            if let n = parts.first.flatMap({ Int($0) }) {
                new.append(RigStep(kind: "focus", preset: n, group: "Focus", label: parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : "FOCUS \(n)", time: 3))
            }
        } else if text.hasPrefix(RigDrag.preset) {
            let parts = text.dropFirst(RigDrag.preset.count).split(separator: "\u{1}", omittingEmptySubsequences: false)
            if let n = parts.first.flatMap({ Int($0) }) {
                new.append(RigStep(kind: "preset", preset: n, group: "Preset", label: parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : "PRESET \(n)", time: 3))
            }
        } else if text.hasPrefix(RigDrag.palettes) {
            let slots = text.dropFirst(RigDrag.palettes.count).split(separator: "\u{1}").map(String.init)
            pick = []; pickAnchor = nil
            var skipped = 0
            for slot in slots {
                if !m.selected.contains(where: { $0.slot == slot }), let p = m.palettes.first(where: { $0.slot == slot }) { m.set(p, true) }
                guard let p = m.selected.first(where: { $0.slot == slot }), p.values.contains(where: { $0.fixture == index }) else { skipped += 1; continue }
                new.append(RigStep(kind: "palette", slot: slot, group: p.group, label: "\(p.group.uppercased()): \(p.label)", time: 2))
            }
            if skipped > 0 { note = "\(skipped) palette\(skipped == 1 ? " doesn't" : "s don't") belong to this fixture type, so \(skipped == 1 ? "it was" : "they were") left out." }
        }
        guard !new.isEmpty, types[id] != nil else { return note }
        let at = min(max(position ?? types[id]!.steps.count, 0), types[id]!.steps.count)
        types[id]!.steps.insert(contentsOf: new, at: at)
        return note
    }

    /// How many rig check cues (in any fixture type's list) use this palette.
    func uses(_ slot: String) -> Int { types.values.reduce(0) { $0 + $1.steps.filter { $0.slot == slot }.count } }

    func removeCues(using slots: Set<String>) {
        for k in types.keys { types[k]?.steps.removeAll { $0.slot.map(slots.contains) ?? false } }
    }

    /// Cues copied from a list, ready to paste into another fixture type's list.
    var clipboard: [RigStep] = []

    func copy(_ ids: Set<UUID>, from id: String) {
        clipboard = (types[id]?.steps ?? []).filter { ids.contains($0.id) }
    }

    /// Pastes the copied cues into a list, keeping only palettes this fixture type has. Returns the new cues' ids and a note when some were left out.
    func paste(into id: String, index: Int, at position: Int?, in m: AppModel) -> (ids: [UUID], note: String?) {
        guard types[id] != nil, !clipboard.isEmpty else { return ([], nil) }
        var new: [RigStep] = [], skipped = 0
        for var step in clipboard {
            if step.kind == "palette" {
                guard let slot = step.slot, let p = m.selected.first(where: { $0.slot == slot }), p.values.contains(where: { $0.fixture == index }) else { skipped += 1; continue }
                _ = p
            }
            step.id = UUID()
            new.append(step)
        }
        let at = min(max(position ?? types[id]!.steps.count, 0), types[id]!.steps.count)
        types[id]!.steps.insert(contentsOf: new, at: at)
        let note = skipped > 0 ? "\(skipped) cue\(skipped == 1 ? " uses a palette" : "s use palettes") this fixture type doesn't have, so \(skipped == 1 ? "it was" : "they were") left out." : nil
        return (new.map(\.id), note)
    }

    /// Puts a template's Rig Check defaults on every list already made, and on every list made from now on.
    func apply(defaults d: RigDefaults) {
        oneList = d.oneList; linkLists = d.linkLists
        for k in types.keys {
            types[k]?.startsFull = d.startsFull; types[k]?.releases = d.releases
            types[k]?.linkMode = LinkMode(rawValue: d.link) ?? .hang
        }
    }

    func ensure(_ id: String, index: Int, in m: AppModel) {
        if types[id] == nil {
            var t = RigType(id: id)
            t.list = 101 + types.count
            if let d = RigDefaults.saved { t.startsFull = d.startsFull; t.releases = d.releases; t.linkMode = LinkMode(rawValue: d.link) ?? .hang }
            types[id] = t
        }
    }


    // MARK: export

    struct Out { var text: String; var warnings: [String] }

    /// Patch records for the real channels entered per fixture type (address 0), so cues can be recorded before the rig is patched.
    func patchLines(_ m: AppModel, persIDs: [Int]) -> [String] {
        var out: [String] = []
        var seen = Set<Int>()
        for (i, f) in m.loaded.enumerated() where i < persIDs.count {
            guard let t = types[f.id], let p = m.libPersonality(for: i) else { continue }
            for c in t.channelList where c != f.leader && !seen.contains(c) {
                seen.insert(c)
                out += ["$Patch \(c) \(persIDs[i]) 0 0 1", "   $$Pers \(p.entry.name)", "   Text \(m.names[i])", " "]
            }
        }
        return out
    }

    /// How many cues a type exports: its ticked cues plus Lights Full, Out and Release when those are on.
    func cueCount(_ t: RigType) -> Int {
        let n = t.steps.filter(\.enabled).count
        return n == 0 ? 0 : n + (t.startsFull ? 2 : 0) + (t.releases ? 1 : 0)
    }

    /// The list and first cue a type really exports with. With one list for the show, later types carry on after earlier ones.
    func place(_ id: String, loaded: [LoadedFixture]) -> (list: Int, first: Int) {
        guard let t = types[id] else { return (101, 1) }
        guard oneList else { return (t.list, t.firstCue) }
        var head: RigType?, next = 0
        for f in loaded {
            guard let u = types[f.id], !u.channelList.isEmpty, cueCount(u) > 0 else { continue }
            if head == nil { head = u; next = u.firstCue }
            if f.id == id { return (head!.list, next) }
            next += cueCount(u)
        }
        return (head?.list ?? t.list, head == nil ? t.firstCue : next)
    }

    var hasCues: Bool { types.values.contains { !$0.channelList.isEmpty && $0.steps.contains(where: \.enabled) } }

    func export(_ m: AppModel, header: Bool = true) -> Out? {
        var lines = header ? ["Ident 3:0", "Manufacturer ETC", "Console Eos", "$$Format 3.20", "$$Title Genius Palette Pro rig check", " "] : []
        var warnings: [String] = []
        var any = false
        var ends: [(at: Int, cue: Int, list: Int, name: String)] = []   // where each exported list ends
        var starts: [(list: Int, first: Int, name: String)] = []
        let pals = Dictionary(m.selected.map { ($0.slot, $0) }, uniquingKeysWith: { a, _ in a })
        var shared: (list: Int, next: Int)?   // with one list, where the next type's cues carry on
        for (i, f) in m.loaded.enumerated() {
            guard var t = types[f.id] else { continue }
            let chans = t.channelList
            let name = m.names[i]
            if chans.isEmpty { warnings.append("\(name): no channels entered, so it was left out."); continue }
            guard let pers = m.personality(for: i) else { warnings.append("\(name): no Eos personality, so it was left out."); continue }
            let has = Set(pers.channels.map(\.param))
            let wide = (pers.channels.first { $0.param == 1 }?.bytes ?? 1) >= 2   // 16-bit intensity takes four hex digits
            let posParams = [2, 3, 78, 79, 73, 76, 200, 219].filter { has.contains($0) }
            let joins = oneList && shared != nil
            if let sh = shared, oneList { t.list = sh.list; t.firstCue = sh.next }
            if !joins { lines += ["$CueList \(t.list)", "   Text \(oneList ? "Rig Check" : "Rig Check - \(name)")", " "] }
            var cue = t.firstCue, first = true
            let listStart = lines.count
            for s in t.steps where s.enabled {
                var refs: [String] = []
                if s.kind == "palette" {
                    guard let slot = s.slot, let p = pals[slot] else { warnings.append("\(name): '\(s.label)' no longer matches a palette, skipped."); continue }
                    let tag = p.type == .color ? "CP" : "BP"
                    for v in p.values where v.fixture == i {
                        if let (id, _) = EosASCIIExport.target(v, pers) { refs.append("\(id)@\(tag)\(p.number)") }
                    }
                } else if let pr = s.preset {
                    switch s.kind {
                    case "intensity": refs = has.contains(1) ? ["1@IP\(pr)"] : []
                    case "colour": refs = [1719, 9, 10, 11, 12, 13, 14, 48, 51, 52, 53, 199, 61, 59].filter { has.contains($0) }.map { "\($0)@CP\(pr)" }
                    case "beam": refs = [73, 76, 78, 79, 200, 201, 206, 219, 221].filter { has.contains($0) }.map { "\($0)@BP\(pr)" }
                    case "focus": refs = posParams.map { "\($0)@FP\(pr)" }
                    default: refs = posParams.map { "\($0)@PR\(pr)" }
                    }
                }
                if refs.isEmpty { warnings.append("\(name): '\(s.label)' has nothing the personality can do, skipped."); continue }
                if first && t.startsFull {
                    // Cue 1 of every list brings the lights to full, so the checks that follow are seen.
                    let t3 = secs(3)
                    lines += ["Cue \(cue) \(t.list)", "   Text Lights Full", "   Up \(t3)", "   $$TimeUp \(t3) 0 0 1", "   Down \(t3)", "   $$TimeDown \(t3) 0 0 1",
                              "   $$TimePosition \(t3) 0 1 1", "   $$TimeColor \(t3) 0 1 1", "   $$TimeGraphic \(t3) 0 1 1", "   $$Assert "]
                    var row = "   $$ChanMove "
                    for c in chans {
                        let tok = " \(c)@H\(wide ? "ffff" : "ff")"
                        if row.count + tok.count > 72 { lines.append(row); row = "   $$ChanMove " }
                        row += tok
                    }
                    lines += [row, " "]
                    cue += 1
                }
                lines.append("Cue \(cue) \(t.list)")
                lines.append("   Text \(s.label)")
                let tu = secs(s.up), td = secs(s.down)
                lines += ["   Up \(tu)", "   $$TimeUp \(tu) 0 0 1", "   Down \(td)", "   $$TimeDown \(td) 0 0 1",
                          "   $$TimePosition \(secs(s.focusT)) 0 1 1", "   $$TimeColor \(secs(s.colorT)) 0 1 1", "   $$TimeGraphic \(secs(s.beamT)) 0 1 1"]
                for c in chans {
                    var row = "   $$Param  \(c)"
                    for tok in refs {
                        if row.count + tok.count > 72 { lines.append(row + " "); row = "   $$Param  \(c)" }
                        row += " " + tok
                    }
                    lines.append(row + " ")
                }
                if s.follow > 0, t.manual != true {
                    lines.append(t.fromCompletion ? "   HangOn \(secs(s.follow))" : "   FollowOn \(secs(s.follow))")
                    lines.append(t.fromCompletion ? "   $$Hang \(secs(s.follow))" : "   $$Follow \(secs(s.follow))")
                }
                lines.append(" ")
                cue += 1; first = false; any = true
            }
            if !first {
                // With Auto Intensity on, the last cue of every list takes the lights out.
                if t.startsFull {
                let t3 = secs(3)
                lines += ["Cue \(cue) \(t.list)", "   Text Out", "   Up \(t3)", "   $$TimeUp \(t3) 0 0 1", "   Down \(t3)", "   $$TimeDown \(t3) 0 0 1",
                          "   $$TimePosition \(t3) 0 1 1", "   $$TimeColor \(t3) 0 1 1", "   $$TimeGraphic \(t3) 0 1 1"]
                var row = "   $$ChanMove "
                for c in chans {
                    let tok = " \(c)@H\(wide ? "0000" : "00")"
                    if row.count + tok.count > 72 { lines.append(row); row = "   $$ChanMove " }
                    row += tok
                }
                lines += [row, " "]
                cue += 1
                }
                if t.releases {
                    let params = ([1, 1719, 9, 10, 11, 12, 13, 14, 48, 51, 52, 53, 199, 61, 59, 73, 76, 78, 79, 200, 201, 206, 219, 221] + posParams).filter { has.contains($0) }
                    lines += ["Cue \(cue) \(t.list)", "   Text Release", "   Up 0", "   $$TimeUp 0 0 0 1", "   Down 0", "   $$TimeDown 0 0 0 1"]
                    for c in chans {
                        var row = "   $$Param  \(c)"
                        for p in Array(NSOrderedSet(array: params)) as! [Int] {
                            let tok = "\(p)@r0"
                            if row.count + tok.count > 72 { lines.append(row + " "); row = "   $$Param  \(c)" }
                            row += " " + tok
                        }
                        lines.append(row + " ")
                    }
                    lines.append(" ")
                    cue += 1
                }
                ends.append((lines.count, cue, t.list, name)); starts.append((t.list, t.firstCue, name))
                if oneList { shared = (t.list, cue) }
            } else if !joins { lines.removeSubrange(listStart - 3..<listStart) }
        }
        guard any else { return nil }
        // Hand over to the next fixture type: an empty cue at the end of each list that links to the first cue of the next list.
        if linkLists && !oneList {
            for k in stride(from: ends.count - 2, through: 0, by: -1) {
                let e = ends[k], next = starts[k + 1]
                lines.insert(contentsOf: ["Cue \(e.cue) \(e.list)", "   Text NEXT: \(next.name)", "   Up 0", "   $$TimeUp 0 0 0 1", "   Down 0", "   $$TimeDown 0 0 0 1",
                                          "   Link \(next.list)/\(next.first)", "   $$Link \(next.list)/\(next.first)", " "], at: e.at)
            }
        }
        return Out(text: lines.joined(separator: "\n") + "\n", warnings: warnings)
    }
}

// MARK: - window

/// Eos-style cue grid: palettes and presets are dragged onto numbered tiles, one tile per cue.
struct RigCheckView: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @State private var status = ""
    @State private var sel: Set<UUID> = []
    @State private var anchor: UUID?
    @State private var hover: Int?
    @State private var editing: UUID?
    @State private var draft = ""
    @State private var allTime = 2.0
    @State private var allFollow = 2.0
    @State private var showAuto = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undo

    private let slate = Theme.tone(0.165, 0.176, 0.22)
    private let navy = Theme.tone(0.05, 0.10, 0.42)
    private let preset = Theme.tone(0.30, 0.12, 0.40)

    private var index: Int? { rig.selected.flatMap { id in m.loaded.firstIndex(where: { $0.id == id }) } }
    private var steps: [RigStep] { rig.selected.flatMap { rig.types[$0]?.steps } ?? [] }

    private func bind<T>(_ kp: WritableKeyPath<RigType, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { rig.selected.flatMap { rig.types[$0]?[keyPath: kp] } ?? fallback }, set: { v in if let id = rig.selected { rig.types[id]?[keyPath: kp] = v } })
    }

    @State private var source = 3

    var body: some View {
        let id = rig.selected
        let ok = id != nil && index != nil && rig.types[id!] != nil
        HStack(spacing: 0) {
            VSplit {
                VStack(spacing: 0) {
                    Picker("", selection: $source) {
                        Text("Presets").tag(0); Text("Intensity Palettes").tag(1); Text("Focus Palettes").tag(2)
                        Text("Color Palettes").tag(3); Text("Beam Palettes").tag(4)
                    }.pickerStyle(.segmented).labelsHidden().padding(8)
                    Divider()
                    switch source {
                    case 0: PresetsView(mode: .presets, allowsAdd: false)
                    case 1: PresetsView(mode: .intensity, allowsAdd: false)
                    case 2: PresetsView(mode: .focus, allowsAdd: false)
                    case 3:
                        VStack(spacing: 0) {
                            FixturePalettes(only: index, fixedType: .color)
                            if rig.presets.contains(where: { $0.group == "colour" }) {
                                Divider()
                                PresetsView(mode: .colour, allowsAdd: false).frame(height: 112)
                            }
                        }
                    default:
                        VStack(spacing: 0) {
                            FixturePalettes(only: index, fixedType: .beam)
                            if rig.presets.contains(where: { $0.group == "beam" }) {
                                Divider()
                                PresetsView(mode: .beam, allowsAdd: false).frame(height: 112)
                            }
                        }
                    }
                }
                .frame(minHeight: 220, idealHeight: 460)
                VStack(spacing: 0) {
                    typeTabs
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.bottom, 6) }
                    Divider()
                    if ok { grid(id: id!, index: index!) }
                    else {
                        Text(m.loaded.isEmpty ? "Load fixtures first." : "Pick a fixture type.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minHeight: 260)
            }
        }
        .background(Theme.well)
        .onAppear { sync() }
        .onChange(of: m.loaded.map(\.id)) { _ in sync() }
        .onChange(of: rig.selected) { _ in sel = []; anchor = nil; editing = nil }
        .sheet(isPresented: $showAuto) { if let id = rig.selected, let i = index { AutoRigCheckWizard(id: id, index: i).environmentObject(m).environmentObject(rig) } }
    }

    private func sync() {
        for (i, f) in m.loaded.enumerated() { rig.ensure(f.id, index: i, in: m) }
        if let sel = rig.selected, !m.loaded.contains(where: { $0.id == sel }) { rig.selected = nil }
    }

    private var typeTabs: some View {
        HStack(alignment: .top, spacing: 12) {
            Flow(spacing: 4, lineSpacing: 4) {
                    ForEach(Array(m.loaded.enumerated()), id: \.element.id) { i, f in
                        let on = rig.selected == f.id
                        let n = rig.types[f.id]?.steps.filter(\.enabled).count ?? 0
                        Button { rig.selected = f.id } label: {
                            HStack(spacing: 6) {
                                Text(m.names[i]).lineLimit(1).fixedSize()
                                if n > 0 { Text("\(n)").font(.system(size: Theme.fCaption, weight: .bold)).padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Capsule().fill(on ? Theme.accent.opacity(0.25) : Theme.wash(0.12))) }
                                if n > 0, rig.types[f.id]?.channelList.isEmpty ?? false {
                                    Circle().fill(Color.orange).frame(width: 7, height: 7).help("No channels entered yet. This list is left out of the export until you add them.")
                                }
                            }
                            .font(.system(size: Theme.fBody, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.accent : Theme.inkDim)
                            .padding(.horizontal, 14).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.raised : Theme.well))
                            .overlay(alignment: .bottom) { if on { Rectangle().fill(Theme.accent).frame(height: 2).padding(.horizontal, 6) } }
                        }.buttonStyle(.plain)
                    }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let id = rig.selected, index != nil {
                HStack(spacing: 14) {
                    if let i = index {
                        HStack(spacing: 6) {
                            Text("By Type").foregroundStyle(Theme.inkDim)
                            Text(String(m.loaded[i].leader)).foregroundStyle(Theme.ink)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("Channels").foregroundStyle(Theme.inkDim)
                        Text((rig.types[id]?.channels ?? "").isEmpty ? "None" : rig.types[id]!.channels).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                }.font(.system(size: Theme.fBody)).frame(height: 30)
                Button { openWindow(id: "cuelist") } label: { Label("Cue List Window", systemImage: "list.number").padding(.horizontal, 4) }
                    .buttonStyle(EosKey()).fixedSize().frame(height: 30)
                Button { showAuto = true } label: { Label("Auto Rig Check", systemImage: "wand.and.stars").padding(.horizontal, 6) }
                    .buttonStyle(EosKeyPrimary()).fixedSize().frame(height: 30)
            }
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: grid

    private func grid(id: String, index i: Int) -> some View {
        let t = rig.types[id]!
        let count = t.steps.count
        let total = max(50, ((count + 14) / 5 + 1) * 5)
        let pals = Dictionary(m.selected.map { ($0.slot, $0) }, uniquingKeysWith: { a, _ in a })
        return GeometryReader { geo in
            let bank = 5, gap: CGFloat = 3, bankGap: CGFloat = 12, minTile: CGFloat = 70
            let avail = geo.size.width - 24
            let bankW: CGFloat = CGFloat(bank) * (minTile + gap) - gap + bankGap
            let banksAcross: Int = max(1, Int((avail + bankGap) / bankW))
            let cols: Int = banksAcross * bank
            let gaps: CGFloat = CGFloat(banksAcross - 1) * bankGap + CGFloat(cols - banksAcross) * gap
            let tileW: CGFloat = (avail - gaps) / CGFloat(cols)
            let rows = stride(from: 0, to: total, by: cols).map { Array($0..<min($0 + cols, total)) }
            ScrollView {
                VStack(alignment: .leading, spacing: gap + 1) {
                    ForEach(rows.indices, id: \.self) { r in
                        HStack(spacing: bankGap) {
                            ForEach(Array(stride(from: 0, to: rows[r].count, by: bank)), id: \.self) { s in
                                HStack(spacing: gap) {
                                    ForEach(Array(rows[r][s..<min(s + bank, rows[r].count)]), id: \.self) { k in
                                        tile(k, t: t, id: id, index: i, pals: pals).frame(width: tileW, height: 70)
                                    }
                                }
                            }
                        }
                    }
                }.padding(12)
            }
            .focusable()
            .onDeleteKey { removeSelected(id) }
            .onCopyKey { rig.copy(sel, from: id); return rig.clipboard.isEmpty ? [] : [NSItemProvider(object: "autopalette-rigcopy" as NSString)] }
            .onPasteKey { pasteCues(id: id, index: i, at: nil) }
        }
    }

    private func pasteCues(id: String, index i: Int, at pos: Int?) {
        let steps = rig.types[id]?.steps ?? []
        let position = pos ?? steps.indices.filter { sel.contains(steps[$0].id) }.max().map { $0 + 1 }
        let r = rig.paste(into: id, index: i, at: position, in: m)
        if !r.ids.isEmpty { sel = Set(r.ids); anchor = r.ids.first }
        if let n = r.note { m.setStatus(n, error: true) }
    }

    @ViewBuilder private func tile(_ k: Int, t: RigType, id: String, index i: Int, pals: [String: Palette]) -> some View {
        let step = k < t.steps.count ? t.steps[k] : nil
        let pal = step?.slot.flatMap { pals[$0] }
        ZStack {
            RoundedRectangle(cornerRadius: Theme.cr).fill(step == nil ? Theme.well : (step!.kind == "focus" ? Theme.tone(0.08, 0.30, 0.32) : step!.kind == "intensity" ? Theme.tone(0.36, 0.27, 0.05) : step!.kind == "colour" ? Theme.tone(0.35, 0.10, 0.25) : step!.kind == "beam" ? Theme.tone(0.05, 0.15, 0.40) : step!.kind == "preset" ? preset : (pal?.type == .beam ? navy : slate)))
            if let step {
                VStack(spacing: 0) {
                    if editing == step.id {
                        TextField("", text: $draft, onCommit: { commit(step.id) })
                            .textFieldStyle(.plain).font(.system(size: Theme.fCaption)).multilineTextAlignment(.center)
                            .padding(2).background(Color.black.opacity(0.6)).cornerRadius(2).padding(.horizontal, 2).padding(.top, 4)
                            .onExitKey { editing = nil }
                    } else {
                        Text(step.label).font(.system(size: Theme.fCaption)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
                            .padding(.horizontal, 3).padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
                if case .rgb(let r, let g, let b)? = pal?.thumb {
                    Triangle().fill(Color(red: r, green: g, blue: b)).frame(width: 18, height: 18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                } else if case .gobo(let key)? = pal?.thumb, let img = m.images[key] {
                    Image(platformImage: img).resizable().scaledToFit().frame(width: 20, height: 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(2)
                }
                if step.follow > 0 {
                    Text("\(t.fromCompletion ? "H" : "F")\(secs(step.follow))").font(.system(size: Theme.fMicro, weight: .bold)).padding(.horizontal, 3)
                        .background(Capsule().fill(Theme.accent)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(2)
                }
            }
            Text(secsLabel(t.firstCue + k)).font(.system(size: Theme.fCaption, weight: .semibold).monospacedDigit())
                .foregroundStyle(step == nil ? Theme.inkDim : Theme.inkDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.horizontal, 4).padding(.bottom, 2)
        }
        .opacity(step?.enabled == false ? 0.4 : 1)
        .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(step.map { sel.contains($0.id) } == true ? Color.orange : (hover == k ? Color.white : Color.clear), lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if let step { sel = [step.id]; anchor = step.id; draft = step.label; editing = step.id } }
        .onTapGesture { editing = nil; click(step, t.steps) }
        .onDrag {
            guard let step else { return NSItemProvider() }
            if !sel.contains(step.id) { sel = [step.id]; anchor = step.id }
            let idx = t.steps.indices.filter { sel.contains(t.steps[$0].id) }.map(String.init).joined(separator: ",")
            return NSItemProvider(object: "autopalette-rigmove:\(idx)" as NSString)
        }
        .contextMenu {
            if let step {
                Button(sel.contains(step.id) && sel.count > 1 ? "Copy \(sel.count) Cues" : "Copy Cue") {
                    if !sel.contains(step.id) { sel = [step.id] }
                    rig.copy(sel, from: id)
                }
            }
            if !rig.clipboard.isEmpty { Button("Paste Cues Here") { pasteCues(id: id, index: i, at: k) } }
            if let step {
                Divider()
                Button(sel.contains(step.id) && sel.count > 1 ? "Remove \(sel.count) cues" : "Remove cue", role: .destructive) {
                    if !sel.contains(step.id) { sel = [step.id] }
                    removeSelected(id)
                }
            }
        }
        .onDrop(of: [.text], isTargeted: Binding(get: { hover == k }, set: { hover = $0 ? k : (hover == k ? nil : hover) })) { providers in
            receive(providers, at: k, id: id, index: i)
        }
        .help(step.map { "\($0.label)\nCue \(secsLabel(t.firstCue + k)), \(secs($0.duration))s" + ($0.note.map { "\n\($0)" } ?? "") + ($0.follow > 0 ? (t.fromCompletion ? ", hangs \(secs($0.follow))s after the fade" : ", follows after \(secs($0.follow))s") : "") } ?? "Cue \(secsLabel(t.firstCue + k)): drop a palette or preset here")
    }

    private func secsLabel(_ n: Int) -> String { String(n) }

    /// Click selects one; shift-click selects the run from the last click; command-click adds or removes one.
    private func click(_ step: RigStep?, _ all: [RigStep]) {
        guard let step else { sel = []; return }
        let flags = Platform.held
        if flags.contains(.shift), let a = anchor, let ia = all.firstIndex(where: { $0.id == a }), let ib = all.firstIndex(where: { $0.id == step.id }) {
            sel = Set(all[min(ia, ib)...max(ia, ib)].map(\.id))
        } else if flags.contains(.command) {
            if sel.contains(step.id) { sel.remove(step.id) } else { sel.insert(step.id) }
            anchor = step.id
        } else { sel = [step.id]; anchor = step.id }
    }

    private func removeSelected(_ id: String) {
        undo?.remember(sel.count > 1 ? "Remove Cues" : "Remove Cue", on: rig, was: rig.types[id]?.steps ?? [], now: { rig.types[id]?.steps ?? [] }, apply: { rig.types[id]?.steps = $0 })
        rig.types[id]?.steps.removeAll { sel.contains($0.id) }
        sel = []; anchor = nil
    }

    private func commit(_ stepID: UUID) {
        let name = draft.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, let id = rig.selected, let k = rig.types[id]?.steps.firstIndex(where: { $0.id == stepID }) { rig.types[id]?.steps[k].label = name }
        editing = nil
    }

    private func receive(_ providers: [NSItemProvider], at k: Int, id: String, index i: Int) -> Bool {
        var texts = [String?](repeating: nil, count: providers.count)
        let group = DispatchGroup()
        for (n, p) in providers.enumerated() where p.canLoadObject(ofClass: NSString.self) {
            group.enter()
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in texts[n] = obj as? String; group.leave() }
        }
        group.notify(queue: .main) {
            var at = k
            for t in texts.compactMap({ $0 }) {
                if t.hasPrefix("autopalette-rigmove:") {
                    let from = t.dropFirst("autopalette-rigmove:".count).split(separator: ",").compactMap { Int($0) }.sorted()
                    guard var list = rig.types[id]?.steps, let first = from.first, first < list.count else { continue }
                    let moving = from.filter { $0 < list.count }.map { list[$0] }
                    let ahead = from.filter { $0 < k }.count          // rows removed before the drop point shift it up
                    for i in from.reversed() where i < list.count { list.remove(at: i) }
                    let to = min(max(k - ahead, 0), list.count)
                    list.insert(contentsOf: moving, at: to)
                    rig.types[id]!.steps = list
                    sel = Set(moving.map(\.id))
                } else {
                    let before = rig.types[id]?.steps.count ?? 0
                    if let n = rig.drop(t, into: id, index: i, at: at, in: m) { status = n }
                    at += (rig.types[id]?.steps.count ?? 0) - before
                }
            }
        }
        return true
    }
}
