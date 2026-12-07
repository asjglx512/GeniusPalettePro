import SwiftUI

/// One thing the Auto Rig Check could test, taken from the user's own palettes and presets.
struct AutoCand: Identifiable {
    let id = UUID()
    var page: Int               // 0 Intensity, 1 Position, 2 Colour, 3 Beam
    var group: String
    var step: RigStep
    var on = true
    var strobe = false          // a real strobe or shutter-open cue: no fade, longer hang
}

enum AutoRig {
    static let pages = ["Intensity", "Position", "Colour", "Beam"]
    static let sizes = ["Quick", "Standard", "Full"]

    /// Default time and hang for each page. Strobe and shutter cues take no fade and hang longer.
    static let defaults: [(time: Double, hang: Double)] = [(2, 3), (3, 3), (1, 2), (2, 3)]
    static let strobeHang = 5.0

    /// Framing shutters (box, frames out, blade angles) belong to Beam; only a plain strobe or shutter group is Intensity.
    static func isStrobe(_ group: String, labels: [String] = []) -> Bool {
        let g = group.lowercased()
        if g.contains("strobe") { return true }
        guard g.contains("shutter"), !g.contains("rotat"), !g.contains("fram"), !g.contains("blade") else { return false }
        let framing = ["box", "frames", "blade", "angle", "rotate", "shaper"]
        return !labels.contains { l in framing.contains { l.lowercased().contains($0) } }
    }

    /// Everything the user has made that belongs to this fixture type, sorted onto the four pages.
    @MainActor static func candidates(index: Int, m: AppModel, rig: RigCheckModel) -> [AutoCand] {
        var out: [AutoCand] = []
        func presets(_ cats: [String], page: Int) {
            for cat in cats {
                for p in rig.presets.filter({ $0.cat == cat }).sorted(by: { $0.number < $1.number }) {
                    let title = cat == "focus" ? "Focus" : cat == "preset" ? "Preset" : cat.capitalized
                    out.append(AutoCand(page: page, group: title + " Palettes", step: RigStep(kind: cat, preset: p.number, group: title, label: p.label, time: 2)))
                }
            }
        }
        presets(["intensity"], page: 0)
        // Palettes made for this fixture, in the order the show lists them.
        let mine = m.selected.filter { $0.gelID == nil && $0.values.contains { $0.fixture == index } }
        var order: [String] = [], by: [String: [Palette]] = [:]
        for p in mine { if by[p.group] == nil { order.append(p.group) }; by[p.group, default: []].append(p) }
        func page(_ g: String, _ p: Palette) -> Int {
            let l = g.lowercased()
            if l.contains("dimm") || l.contains("fan") || l.contains("cool") || isStrobe(g, labels: by[g]!.map(\.label)) { return 0 }
            return p.type == .color ? 2 : 3
        }
        let ranked = order.enumerated().sorted { (RigCheckModel.rank($0.element), $0.offset) < (RigCheckModel.rank($1.element), $1.offset) }.map(\.element)
        for g in ranked {
            let strobe = isStrobe(g, labels: by[g]!.map(\.label))
            for p in by[g]! {
                out.append(AutoCand(page: page(g, p), group: g, step: RigStep(kind: "palette", slot: p.slot, group: g, label: "\(g.uppercased()): \(p.label)", time: 2), strobe: strobe))
            }
        }
        presets(["focus", "preset"], page: 1)
        presets(["colour"], page: 2)
        presets(["beam"], page: 3)
        return out.sorted { $0.page < $1.page }   // stable: keeps the order made above within a page
    }

    /// Ticks each group for a size: Quick is the first and last, Standard thins long runs, Full is everything.
    static func tick(_ c: inout [AutoCand], size: Int) {
        var groups: [String: [Int]] = [:]
        for (i, x) in c.enumerated() { groups["\(x.page)|\(x.group)", default: []].append(i) }
        for (_, idx) in groups {
            let n = idx.count
            for (k, i) in idx.enumerated() {
                switch size {
                case 0: c[i].on = n <= 2 || k == 0 || k == n - 1
                case 1: c[i].on = n <= 6 || k % 2 == 0 || k == n - 1
                default: c[i].on = true
                }
            }
        }
    }

    /// A short note telling the operator what to look for.
    static func note(_ group: String, _ label: String, page: Int) -> String {
        let g = group.lowercased()
        func has(_ k: String...) -> Bool { k.contains { g.contains($0) } }
        if has("strobe") { return "Flash is crisp and even. Confirm it stops cleanly." }
        if has("shutter") && page == 3 { return "Framing shutters reach their marks and sit square." }
        if has("shutter") && !has("fram") { return "Beam cuts cleanly. Closed is fully dark." }
        if has("dimm") { return "Light is on, steady and the same on every fixture. No flicker or stepping." }
        if has("fan", "cool") { return "Fan runs and the fixture stays quiet enough for the show." }
        if has("zoom") { return "Zoom reaches both ends smoothly and matches across fixtures." }
        if has("iris") { return "Iris closes and opens evenly with no sticking." }
        if has("frost", "diffus") { return "Frost or diffusion softens the edge evenly." }
        if has("focus", "edge") { return "Edge is sharp at one end and soft at the other." }
        if has("fram", "blade") { return "Framing shutters reach their marks and sit square." }
        if has("prism") { return "Prism inserts cleanly and rotates smoothly." }
        if has("gobo") { return "Gobo is crisp, centred and rotates or shakes as expected." }
        if has("anim") { return "Animation wheel inserts and rotates smoothly." }
        if has("fidel") { return "Fidelity wheel inserts cleanly." }
        if has("cto", "ctb", "ctc", "tint", "hue", "sat", "temp") { return "Colour temperature moves smoothly and matches across fixtures." }
        switch page {
        case 0: return "Level is the same on every fixture."
        case 1: return "Every fixture arrives on the same mark and holds still."
        case 2: return "Colour is correct and the same on every fixture."
        default: return "\(label) is correct and the same on every fixture."
        }
    }
}

// MARK: - the wizard

struct AutoRigCheckWizard: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    let id: String
    let index: Int

    @State private var cands: [AutoCand] = []
    @State private var size = 1
    @State private var at = 0                         // position among the shown steps
    @State private var times: [Double] = AutoRig.defaults.map(\.time)
    @State private var hangs: [Double] = AutoRig.defaults.map(\.hang)
    @State private var linkMode: LinkMode = .hang
    @State private var openList = true
    @State private var confirm = false

    private var shown: [Int] { (0..<4).filter { p in cands.contains { $0.page == p } } }
    private var titles: [String] { shown.map { AutoRig.pages[$0] } + ["Review"] }
    private var onReview: Bool { at >= shown.count }
    private var ticked: Int { cands.filter(\.on).count }
    private var existing: Int { rig.types[id]?.steps.count ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Auto Rig Check: \(m.names[index])").font(.title2.weight(.semibold))
                HStack(spacing: 20) {
                    WizardSteps(titles: titles, at: at, onSelect: { at = $0 })
                    Text("Size").foregroundStyle(Theme.inkDim)
                    Picker("", selection: Binding(get: { size }, set: { size = $0; AutoRig.tick(&cands, size: $0) })) {
                        ForEach(AutoRig.sizes.indices, id: \.self) { Text(AutoRig.sizes[$0]).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
            }.padding(.horizontal, 24).padding(.vertical, 20)
            Divider().overlay(Theme.hairline)
            Group {
                if shown.isEmpty { empty } else if onReview { review } else { page(shown[at]) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            HStack {
                Text("\(ticked) Cue\(ticked == 1 ? "" : "s") Ticked").foregroundStyle(Theme.inkDim)
                Spacer()
                HStack(spacing: 12) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).frame(width: 150)
                    if at > 0 { Button("Back") { at -= 1 }.frame(width: 150) }
                    if !onReview && !shown.isEmpty { Button("Next") { at += 1 }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).frame(width: 150) }
                    if onReview && ticked > 0 {
                        Button("Build Rig Check") { if existing > 0 { confirm = true } else { build() } }
                            .buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).frame(width: 150)
                    }
                }
            }.padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 880, height: 700).background(Theme.bg).appearance()
        .onAppear {
            cands = AutoRig.candidates(index: index, m: m, rig: rig)
            AutoRig.tick(&cands, size: size)
            linkMode = rig.types[id]?.linkMode ?? .hang
        }
        .confirmationDialog("Replace the existing cue list?", isPresented: $confirm) {
            Button("Replace \(existing) Cue\(existing == 1 ? "" : "s")", role: .destructive) { build() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The \(existing) cue\(existing == 1 ? "" : "s") already in this list will be replaced.") }
    }

    private var empty: some View {
        Text("There Are No Palettes or Presets for This Fixture Yet. Make Some First, Then Build the Rig Check From Them.")
            .multilineTextAlignment(.center).foregroundStyle(Theme.inkDim).padding(40)
    }

    // MARK: pages

    private func page(_ p: Int) -> some View {
        let groups = cands.filter { $0.page == p }.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Time").foregroundStyle(Theme.inkDim)
                TextField("", value: $times[p], format: .number).multilineTextAlignment(.center).frame(width: 60)
                Text("Hang").foregroundStyle(Theme.inkDim).padding(.leading, 10)
                TextField("", value: $hangs[p], format: .number).multilineTextAlignment(.center).frame(width: 60)
                Button("Reset") { times[p] = AutoRig.defaults[p].time; hangs[p] = AutoRig.defaults[p].hang }.frame(width: 80)
                Spacer()
                Button("Tick All") { setPage(p, true) }.frame(width: 100)
                Button("Untick All") { setPage(p, false) }.frame(width: 100)
            }.padding(.horizontal, 24).padding(.vertical, 14)
            Divider().overlay(Theme.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(groups, id: \.self) { g in
                        let idx = cands.indices.filter { cands[$0].page == p && cands[$0].group == g }
                        let all = idx.allSatisfy { cands[$0].on }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(g).font(.system(size: 14, weight: .semibold))
                                Spacer()
                                Text("\(idx.filter { cands[$0].on }.count) of \(idx.count)").foregroundStyle(Theme.inkDim)
                                Button(all ? "Untick Group" : "Tick Group") { for i in idx { cands[i].on = !all } }.frame(width: 110)
                            }
                            Flow(spacing: 8, lineSpacing: 8) {
                                ForEach(idx, id: \.self) { i in chip(i) }
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.raised))
                    }
                }.padding(24)
            }
        }
    }

    private func chip(_ i: Int) -> some View {
        let on = cands[i].on
        let name = cands[i].step.label.components(separatedBy: ": ").last ?? cands[i].step.label
        return Button { cands[i].on.toggle() } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular))
            }
            .foregroundStyle(on ? Theme.onAccent : Theme.inkDim)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.accent : Theme.well))
        }.buttonStyle(.plain)
    }

    private func setPage(_ p: Int, _ on: Bool) { for i in cands.indices where cands[i].page == p { cands[i].on = on } }

    // MARK: review

    private var review: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(shown, id: \.self) { p in
                    let n = cands.filter { $0.page == p && $0.on }.count
                    HStack { Text(AutoRig.pages[p]).font(.system(size: 14, weight: .semibold)).frame(width: 110, alignment: .leading)
                             Text("\(n) Cue\(n == 1 ? "" : "s")").frame(width: 80, alignment: .leading)
                             Text("\(secs(times[p]))s Time, \(secs(hangs[p]))s Hang").foregroundStyle(Theme.inkDim) }
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.raised))
            ForEach((0..<4).filter { !shown.contains($0) }, id: \.self) { p in
                Text("\(AutoRig.pages[p]) Has Nothing to Test, So It Was Skipped").foregroundStyle(Theme.inkDim)
            }
            ForEach(warnings, id: \.self) { w in Label(w, systemImage: "exclamationmark.triangle").foregroundStyle(Color.orange).font(.system(size: 12)) }
            Divider().overlay(Theme.hairline)
            HStack {
                Text("Cue Link")
                Spacer()
                Picker("", selection: $linkMode) { ForEach(LinkMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
            Toggle("Link Each List to the Next", isOn: $rig.linkLists)
            Toggle("Open the Cue List When Built", isOn: $openList)
            if existing > 0 { Text("The \(existing) cue\(existing == 1 ? "" : "s") already in this list will be replaced.").foregroundStyle(Theme.inkDim) }
            Spacer()
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func secs(_ v: Double) -> String { v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v) }

    /// Things the fixture can do that nothing in the show tests yet.
    private var warnings: [String] {
        guard let pers = m.personality(for: index) else { return [] }
        let has = Set(pers.channels.map(\.param))
        let groups = cands.map { $0.group.lowercased() }
        let checks: [(Int, String)] = [(79, "zoom"), (73, "iris"), (76, "frost"), (78, "focus"), (200, "gobo")]
        return checks.filter { c in has.contains(c.0) && !groups.contains { g in g.contains(c.1) } }
            .map { c in "The fixture has \(c.1.capitalized), but there is no \(c.1.capitalized) palette to test it. Make one and drag it into the cue list." }
    }

    // MARK: build

    private func build() {
        var steps: [RigStep] = []
        for p in 0..<4 {
            for c in cands where c.page == p && c.on {
                var s = c.step
                let strobe = c.strobe
                let t = strobe ? 0 : times[p], h = strobe ? AutoRig.strobeHang : hangs[p]
                s.setAll(t)
                s.follow = h > 0 && linkMode != .manual ? (linkMode == .hang ? h : t + h) : 0
                steps.append(s)
            }
        }
        rig.types[id]?.steps = steps
        rig.types[id]?.linkMode = linkMode
        rig.types[id]?.startsFull = true
        m.setStatus("Built \(steps.count) cues for \(m.names[index])")
        dismiss()
        if openList { openWindow(id: "cuelist") }
    }
}
