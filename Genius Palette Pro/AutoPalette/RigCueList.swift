import SwiftUI

/// Eos-style cue list in its own window: every cue of the chosen fixture type's rig check, editable in place.
struct RigCueListView: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @State private var picks: Set<UUID> = []
    @State private var allTime = 2.0
    @State private var allFollow = 2.0
    @State private var confirmClear = false
    @Environment(\.undoManager) private var undo

    private let w = (tick: CGFloat(30), cue: CGFloat(64), time: CGFloat(68), dur: CGFloat(60), fw: CGFloat(70), link: CGFloat(84))

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.hairline)
            if let id = rig.selected, rig.types[id] != nil { allCues(id) ; Divider().overlay(Theme.hairline) }
            if let id = rig.selected, let t = rig.types[id] {
                columns(t)
                Divider().overlay(Theme.hairline)
                list(id: id, t: t)
            } else {
                Text(m.loaded.isEmpty ? "Load Fixtures First" : "Pick a Fixture Type")
                    .foregroundStyle(Theme.inkDim).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 920, minHeight: 420)
        .background(Theme.bg).appearance().buttonStyle(EosKey())
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 14) {
            Picker("", selection: Binding(get: { rig.selected ?? "" }, set: { rig.selected = $0 })) {
                ForEach(Array(m.loaded.enumerated()), id: \.element.id) { i, f in Text(m.names[i]).tag(f.id) }
            }.labelsHidden().frame(width: 240)
            if let id = rig.selected, rig.types[id] != nil {
                HStack(spacing: 4) { Text("Cue List"); TextField("", value: tb(id, \.list, 101), format: .number.grouping(.never)).frame(width: 56) }
                HStack(spacing: 4) { Text("First Cue"); TextField("", value: tb(id, \.firstCue, 1), format: .number.grouping(.never)).frame(width: 46) }
                Toggle("Auto Intensity", isOn: Binding(get: { rig.types[id]?.startsFull ?? true }, set: { rig.types[id]?.startsFull = $0 }))
                Toggle("Release At End", isOn: Binding(get: { rig.types[id]?.releases ?? false }, set: { rig.types[id]?.releases = $0 }))
            }
            Toggle("One Cue List for the Show", isOn: $rig.oneList)
            if !rig.oneList { Toggle("Link Each List to the Next", isOn: $rig.linkLists) }
            Spacer()
        }.font(.system(size: Theme.fBody)).padding(10)
    }

    private func allCues(_ id: String) -> some View {
        let manual = rig.types[id]?.manual == true
        let all = { (f: (inout RigStep) -> Void) in for k in rig.types[id]!.steps.indices { f(&rig.types[id]!.steps[k]) } }
        return HStack(spacing: 10) {
            Text("All Cues").foregroundStyle(Theme.inkDim)
            Text("Time"); TextField("", value: $allTime, format: .number).multilineTextAlignment(.center).frame(width: 52)
            Button { all { $0.setAll(allTime) } } label: { Text("Set").frame(width: 56) }
            Divider().frame(height: 18).padding(.horizontal, 6)
            Picker("", selection: tb(id, \.linkMode, .follow)) { ForEach(LinkMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().frame(width: 210)
            if !manual {
                TextField("", value: $allFollow, format: .number).multilineTextAlignment(.center).frame(width: 52)
                Button { all { $0.follow = allFollow } } label: { Text("Set").frame(width: 56) }
            }
            Spacer()
            Button(role: .destructive) { confirmClear = true } label: { Label("Clear List", systemImage: "trash") }
                .disabled(rig.types[id]?.steps.isEmpty ?? true)
        }.font(.system(size: Theme.fBody)).padding(.horizontal, 10).padding(.vertical, 7)
        .confirmationDialog("Clear This List?", isPresented: $confirmClear) {
            Button("Clear This List", role: .destructive) { snapshot(id, "Clear List"); rig.types[id]?.steps = []; picks = [] }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Every cue in this fixture type's list is removed.") }
    }

    private func tb<T>(_ id: String, _ kp: WritableKeyPath<RigType, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { rig.types[id]?[keyPath: kp] ?? fallback }, set: { rig.types[id]?[keyPath: kp] = $0 })
    }

    // MARK: columns

    private let screen = Color(white: 0.045)
    private let box = Color(white: 0.55)

    /// A column of the console-style list. Only the main sections are divided; cells have no borders of their own.
    private func cell<C: View>(_ width: CGFloat?, divider: Bool = false, align: Alignment = .center, @ViewBuilder _ c: () -> C) -> some View {
        ZStack(alignment: align) { Color.clear; c() }.padding(.horizontal, 4)
            .frame(width: width, alignment: align)
            .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity, alignment: align)
            .overlay(alignment: .trailing) { if divider { Rectangle().fill(Color(white: 0.2)).frame(width: 1) } }
    }

    private func head(_ s: String) -> some View { Text(s).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true) }

    private func columns(_ t: RigType) -> some View {
        HStack(spacing: 0) {
            cell(w.tick) { Color.clear }
            cell(w.cue, divider: true, align: .leading) { head("Cue") }
            cell(w.time) { head("Int\nUp") }; cell(w.time) { head("Int\nDown") }
            cell(w.time) { head("Focus") }; cell(w.time) { head(String(localized: "Color")) }; cell(w.time) { head("Beam") }
            cell(w.dur, divider: true) { head("Dur") }
            cell(w.fw) { head("Fw/Hg") }; cell(w.link, divider: true) { head("Link") }
            cell(nil, align: .leading) { head("Label") }
        }
        .font(.system(size: Theme.fBody)).foregroundStyle(Color(white: 0.7))
        .frame(height: 40).background(screen).environment(\.colorScheme, .dark)
    }

    // MARK: rows

    /// Cue numbers as the export will number them: Auto Intensity first when on, then each ticked cue in order.
    private func numbers(_ t: RigType, first: Int) -> [UUID: Int] {
        var n = first + (t.startsFull ? 1 : 0), out: [UUID: Int] = [:]
        for s in t.steps where s.enabled { out[s.id] = n; n += 1 }
        return out
    }

    /// Which time columns a cue really uses, so only those are drawn as boxes.
    private enum Col { case intensity, focus, colour, beam }
    private func column(of s: RigStep, _ pals: [String: PaletteType]) -> Col {
        switch s.kind {
        case "intensity": return .intensity
        case "colour": return .colour
        case "beam": return .beam
        case "focus", "preset": return .focus
        default: return s.slot.flatMap { pals[$0] } == .color ? .colour : .beam
        }
    }

    private func list(id: String, t: RigType) -> some View {
        let first = rig.place(id, loaded: m.loaded).first
        let nums = numbers(t, first: first)
        let last = first + (t.startsFull ? 1 : 0) + t.steps.filter(\.enabled).count
        let rel = last + (t.startsFull ? 1 : 0)
        let pals = Dictionary(m.selected.map { ($0.slot, $0.type) }, uniquingKeysWith: { a, _ in a })
        // A cue that starts by itself because the cue before it has a follow or hang is drawn indented with an arrow, as the console does.
        var follows: [UUID: Bool] = [:], prev = false
        for s in t.steps where s.enabled { follows[s.id] = prev; prev = s.follow > 0 }
        return List(selection: $picks) {
            if t.startsFull { fixedRow("\(first)", "Lights Full") }
            ForEach(t.steps) { s in row(id: id, s: s, number: nums[s.id], col: column(of: s, pals), follows: follows[s.id] ?? false, hang: t.fromCompletion) }
                .onMove { from, to in rig.types[id]?.steps.move(fromOffsets: from, toOffset: to) }
            if t.startsFull { fixedRow("\(last)", "Out", link: t.releases ? "" : rig.linkLists ? "Next List" : "") }
            if t.releases { fixedRow("\(rel)", "Release", link: rig.linkLists ? "Next List" : "", time: "0") }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(screen).environment(\.colorScheme, .dark)  // the grid is always a dark console screen
        .onDeleteKey { remove(id: id) }
        .onCopyKey { rig.copy(picks, from: id); return rig.clipboard.isEmpty ? [] : [NSItemProvider(object: "autopalette-rigcopy" as NSString)] }
        .onPasteKey { paste(id: id) }
    }

    private func outline<C: View>(_ c: () -> C) -> some View {
        c().frame(height: 24).overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(box, lineWidth: 1))
    }

    private func fixedRow(_ cue: String, _ label: String, link: String = "", time: String = "3") -> some View {
        HStack(spacing: 0) {
            cell(w.tick) { Color.clear }
            cell(w.cue, divider: true, align: .leading) { Text(cue).font(.system(size: Theme.fTitle, weight: .bold)).foregroundStyle(Color(white: 0.55)) }
            cell(w.time * 2) { outline { Text(time).foregroundStyle(Color(white: 0.55)).frame(maxWidth: .infinity) } }
            cell(w.time) { Color.clear }; cell(w.time) { Color.clear }; cell(w.time) { Color.clear }
            cell(w.dur, divider: true) { Text(time).foregroundStyle(Color(white: 0.45)) }
            cell(w.fw) { Color.clear }; cell(w.link, divider: true) { Text(link).foregroundStyle(Color(white: 0.55)) }
            cell(nil, align: .leading) { Text(label).foregroundStyle(Color(white: 0.55)) }
        }
        .font(.system(size: Theme.fLabel).monospacedDigit())
        .listRowInsets(EdgeInsets()).frame(height: 35).background(screen)
    }

    private func row(id: String, s: RigStep, number: Int?, col: Col, follows: Bool, hang: Bool) -> some View {
        let on = picks.contains(s.id)
        let up = sbind(id, s.id, \.up, 0), down = sbind(id, s.id, \.down, 0)
        return HStack(spacing: 0) {
            cell(w.tick) {
                let enabled = sbind(id, s.id, \.enabled, true)
                Button { enabled.wrappedValue.toggle() } label: {
                    RoundedRectangle(cornerRadius: Theme.crTiny).fill(enabled.wrappedValue ? Theme.accent : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(enabled.wrappedValue ? Theme.accent : box, lineWidth: 1)).frame(width: 12, height: 12)
                }.buttonStyle(.plain)
            }
            cell(w.cue, divider: true, align: .leading) {
                HStack(spacing: 3) {
                    if follows { Image(systemName: "chevron.right").font(.system(size: Theme.fMicro, weight: .bold)).foregroundStyle(Color(white: 0.7)) }
                    Text(number.map(String.init) ?? "–").font(.system(size: Theme.fTitle, weight: .bold))
                }
                    .padding(.leading, follows ? 14 : 6).padding(.trailing, 6).frame(height: 26)
                    .overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(on ? Theme.accent : Color.clear, lineWidth: 1.5))
            }
            if col == .intensity {
                if up.wrappedValue == down.wrappedValue {
                    cell(w.time * 2) { outline { num(Binding(get: { up.wrappedValue }, set: { up.wrappedValue = $0; down.wrappedValue = $0 })) } }
                } else {
                    cell(w.time) { outline { num(up) } }; cell(w.time) { outline { num(down) } }
                }
            } else {
                cell(w.time) { Color.clear }; cell(w.time) { Color.clear }
            }
            cell(w.time) { if col == .focus { outline { num(sbind(id, s.id, \.focusT, 0)) } } }
            cell(w.time) { if col == .colour { outline { num(sbind(id, s.id, \.colorT, 0)) } } }
            cell(w.time) { if col == .beam { outline { num(sbind(id, s.id, \.beamT, 0)) } } }
            cell(w.dur, divider: true) { Text(secsText(s.duration)).foregroundStyle(Color(white: 0.55)) }
            cell(w.fw) {
                if s.follow > 0 || on {
                    HStack(spacing: 2) {
                        if s.follow > 0 { Text(hang ? "H" : "F").foregroundStyle(Color(white: 0.7)) }
                        num(sbind(id, s.id, \.follow, 0), dim: s.follow == 0).frame(width: 36)
                    }
                    .padding(.horizontal, 6).frame(height: 24)
                    .overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(Color(white: s.follow > 0 ? 0.4 : 0.22), lineWidth: 1))
                }
            }
            cell(w.link, divider: true) { Color.clear }
            cell(nil, align: .leading) { TextField("Label", text: sbind(id, s.id, \.label, "")).textFieldStyle(.plain) }
        }
        .font(.system(size: Theme.fLabel).monospacedDigit()).opacity(s.enabled ? 1 : 0.4)
        .listRowInsets(EdgeInsets()).frame(height: 35)
        .background(on ? Color(white: 0.13) : screen)
        .contextMenu {
            Button(on && picks.count > 1 ? "Copy \(picks.count) Cues" : "Copy Cue") { if !on { picks = [s.id] }; rig.copy(picks, from: id) }
            if !rig.clipboard.isEmpty { Button("Paste After") { if !on { picks = [s.id] }; paste(id: id) } }
            Divider()
            Button(on && picks.count > 1 ? "Delete \(picks.count) Cues" : "Delete Cue", role: .destructive) { if !on { picks = [s.id] }; remove(id: id) }
        }
    }

    private func paste(id: String) {
        guard let i = m.loaded.firstIndex(where: { $0.id == id }), let steps = rig.types[id]?.steps else { return }
        let at = steps.indices.filter { picks.contains(steps[$0].id) }.max().map { $0 + 1 }
        let r = rig.paste(into: id, index: i, at: at, in: m)
        if !r.ids.isEmpty { picks = Set(r.ids) }
        if let n = r.note { m.setStatus(n, error: true) }
    }

    private func snapshot(_ id: String, _ name: String) {
        undo?.remember(name, on: rig, was: rig.types[id]?.steps ?? [], now: { rig.types[id]?.steps ?? [] }, apply: { rig.types[id]?.steps = $0 })
    }

    private func remove(id: String) {
        snapshot(id, picks.count > 1 ? "Delete Cues" : "Delete Cue")
        rig.types[id]?.steps.removeAll { picks.contains($0.id) }
        picks = []
    }

    private func num(_ b: Binding<Double>, dim: Bool = false) -> some View {
        TextField("", value: b, format: .number).textFieldStyle(.plain).multilineTextAlignment(.center)
            .foregroundStyle(dim ? Color(white: 0.45) : Theme.ink)
    }

    private func secsText(_ v: Double) -> String { v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v) }

    private func sbind<T>(_ id: String, _ sid: UUID, _ kp: WritableKeyPath<RigStep, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { rig.types[id]?.steps.first(where: { $0.id == sid })?[keyPath: kp] ?? fallback },
                set: { v in if let k = rig.types[id]?.steps.firstIndex(where: { $0.id == sid }) { rig.types[id]!.steps[k][keyPath: kp] = v } })
    }
}
