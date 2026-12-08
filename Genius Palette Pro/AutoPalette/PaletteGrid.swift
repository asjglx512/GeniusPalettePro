import SwiftUI

/// Eos-style direct-select view of the palettes that will be exported: one tile per palette number, grouped in banks of five,
/// with empty numbers left blank so gaps and clashes are obvious.
struct PaletteGrid: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @State private var pendingDelete: [Palette] = []
    @State private var type: PaletteType = .color
    @State private var page: Int? = nil     // hundreds: 0 = numbers 0-99; nil = first page that has palettes
    @State private var sel: Set<String> = []   // Palette.slot of selected tiles
    @State private var anchor: String? = nil
    @State private var editing: String? = nil  // number of the tile being renamed
    @State private var draft = ""
    @State private var hover: String? = nil    // number of the tile being dragged over
    @State private var dragFrom: String? = nil // number of the tile being dragged
    @State private var flexi = false           // packs the palettes together, hiding empty numbers (numbers don't change)
    @State private var jumping = false
    @State private var jumpText = ""
    @State private var scrollTarget: String? = nil
    @State private var tabHover: Int? = nil    // page tab a drag is hovering over

    struct Cell: Identifiable {
        var id: String { number }
        var number: String
        var whole: Int
        var palettes: [Palette]
    }

    private let pageSize = 100
    private let navy = Theme.tone(0.05, 0.10, 0.42)
    private let slate = Theme.tone(0.165, 0.176, 0.22)

    private func whole(_ p: Palette) -> Int? { Double(p.number).map { Int($0) } }

    /// The page being shown: the chosen one if it has palettes, else the first that does.
    private var curPage: Int { page ?? populated.first ?? 0 }

    private var ofType: [Palette] { m.selected.filter { $0.type == type } }
    private var populated: [Int] { Array(Set(ofType.compactMap(whole).map { $0 / pageSize })).sorted() }
    /// Populated pages plus the next empty one, so palettes can be dragged onto fresh numbers.
    private var pages: [Int] { Array(Set(populated).union([(populated.last ?? -1) + 1, curPage])).sorted() }

    // MARK: selection and moving

    private func click(_ c: Cell) {
        guard let p = c.palettes.first else { sel = []; return }
        let shift = Platform.shiftDown || Platform.commandDown
        if shift {
            if Platform.shiftDown, let a = anchor, let ia = visible.firstIndex(where: { $0.palettes.first?.slot == a }),
               let ib = visible.firstIndex(where: { $0.id == c.id }) {
                for cell in visible[min(ia, ib)...max(ia, ib)] { if let q = cell.palettes.first { sel.insert(q.slot) } }
            } else if sel.contains(p.slot) { sel.remove(p.slot) } else { sel.insert(p.slot) }
        } else { sel = [p.slot] }
        anchor = p.slot
    }

    /// What a delete applies to: the whole selection when the tile is part of it, else just that tile.
    private func deleteTargets(_ c: Cell?) -> [Palette] {
        if let c, let p = c.palettes.first, !sel.contains(p.slot) { return c.palettes }
        return ofType.filter { sel.contains($0.slot) }
    }

    /// Takes palettes out of the show. A single palette goes straight away; several, or any a rig check cue uses, ask first.
    private func requestDelete(_ ps: [Palette]) {
        guard !ps.isEmpty else { return }
        if ps.count > 1 || ps.contains(where: { rig.uses($0.slot) > 0 }) { pendingDelete = ps } else { delete(ps) }
    }

    private func delete(_ ps: [Palette]) {
        rig.removeCues(using: Set(ps.map(\.slot)))
        for p in ps { if let g = p.gelID { m.gelSelection.remove(g) } else { m.set(p, false) } }
        sel = []; anchor = nil; pendingDelete = []
    }

    private var pendingCues: Int { pendingDelete.reduce(0) { $0 + rig.uses($1.slot) } }

    private var visible: [Cell] { flexi ? flexiCells : cells(for: curPage) }

    /// Every palette of this type in number order, one tile per number, with no empty tiles between.
    private var flexiCells: [Cell] {
        var by: [String: [Palette]] = [:]
        for p in ofType { by[p.number, default: []].append(p) }
        return by.keys.sorted { GelNumbering.value($0) < GelNumbering.value($1) }
            .map { Cell(number: $0, whole: parts($0).whole, palettes: by[$0]!) }
    }

    /// Jump To: a palette number, or part of a palette's name.
    private func jumpTo(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        var target: (type: PaletteType, number: String, slots: Set<String>)?
        if let n = Double(t) {
            let here = ofType.filter { GelNumbering.value($0.number) == n }
            let near = ofType.map(\.number).sorted { GelNumbering.value($0) < GelNumbering.value($1) }.first { GelNumbering.value($0) >= n }
            target = (type, here.first?.number ?? near ?? String(Int(n)), Set(here.map(\.slot)))
        } else {
            let q = t.lowercased()
            for ty in [type, type == .color ? PaletteType.beam : .color] {
                let hits = m.selected.filter { $0.type == ty && $0.label.lowercased().contains(q) }
                if let f = hits.first { target = (ty, f.number, [f.slot]); break }
            }
        }
        guard let tg = target else { m.setStatus("No palette matches \"\(t)\".", error: true); return }
        jumping = false; jumpText = ""
        let go = { page = Int(Double(tg.number) ?? 0) / pageSize; sel = tg.slots; anchor = tg.slots.first; scrollTarget = tg.number }
        if tg.type != type { type = tg.type; DispatchQueue.main.async(execute: go) } else { go() }
    }

    private func parts(_ s: String) -> (whole: Int, suffix: String) {
        guard let dot = s.firstIndex(of: ".") else { return (Int(s) ?? 0, "") }
        return (Int(s[s.startIndex..<dot]) ?? 0, String(s[dot...]))
    }
    private func shifted(_ s: String, by d: Int) -> String { let q = parts(s); return "\(max(0, q.whole + d))\(q.suffix)" }
    private func val(_ p: Palette) -> Double { GelNumbering.value(p.number) }

    /// Moves the selection by the distance between the grabbed tile and the drop tile, so gaps inside the selection stay.
    /// A plain drop swaps a single palette with whatever is there and leaves any that would collide; Option pushes the rest along.
    private func move(to number: String, push: Bool) {
        let moving = ofType.filter { sel.contains($0.slot) }.sorted { val($0) < val($1) }
        guard !moving.isEmpty else { return }
        let from = dragFrom ?? moving[0].number
        let d = parts(number).whole - parts(from).whole
        defer { dragFrom = nil }
        guard d != 0 else { return }
        let slots = Set(moving.map(\.slot))
        let others = ofType.filter { !slots.contains($0.slot) }.sorted { val($0) < val($1) }
        let targets = moving.map { shifted($0.number, by: d) }
        var out: [String: String] = [:]
        if push {
            var occupied = Set(targets)
            for (p, t) in zip(moving, targets) { out[p.slot] = t }
            for o in others {
                var n = o.number
                while occupied.contains(n) { n = shifted(n, by: 1) }
                if n != o.number { out[o.slot] = n }
                occupied.insert(n)
            }
        } else {
            for (p, t) in zip(moving, targets) {
                if let o = others.first(where: { $0.number == t }) {
                    if moving.count == 1 { out[o.slot] = p.number; out[p.slot] = t }
                } else { out[p.slot] = t }
            }
        }
        for (slot, n) in out { m.numberOverride[slot] = n }
        page = parts(targets.first ?? number).whole / pageSize
    }

    private func selectBank(_ cs: ArraySlice<Cell>) {
        let slots = cs.flatMap(\.palettes).map(\.slot)
        if Platform.shiftDown || Platform.commandDown { sel.formUnion(slots) } else { sel = Set(slots) }
        anchor = slots.first
    }

    /// Stores the typed name; an empty or unchanged name goes back to the generated one.
    private func commitRename(_ p: Palette) {
        let name = draft.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { m.labelOverride[p.slot] = nil } else { m.labelOverride[p.slot] = name }
        editing = nil
    }

    private func dragStart(_ c: Cell) -> NSItemProvider {
        dragFrom = c.number
        if let p = c.palettes.first, !sel.contains(p.slot) { sel = [p.slot]; anchor = p.slot }
        let slots = ofType.filter { sel.contains($0.slot) }.sorted { GelNumbering.value($0.number) < GelNumbering.value($1.number) }.map(\.slot)
        return NSItemProvider(object: RigDrag.payload(slots: slots) as NSString)
    }

    private func cells(for pg: Int) -> [Cell] {
        let ps = ofType
        var out: [Cell] = []
        for n in (pg * pageSize)..<((pg + 1) * pageSize) {
            let here = ps.filter { whole($0) == n }
            out.append(Cell(number: String(n), whole: n, palettes: here.filter { $0.number == String(n) }))
            let decimals = Set(here.map(\.number).filter { $0 != String(n) }).sorted { GelNumbering.value($0) < GelNumbering.value($1) }
            for d in decimals { out.append(Cell(number: d, whole: n, palettes: here.filter { $0.number == d })) }
        }
        return out
    }

    var body: some View {
        let clashes = m.collisions
        VStack(spacing: 0) {
            if !clashes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Label("\(clashes.count) palette numbers are used twice",
                              systemImage: "exclamationmark.triangle.fill").font(.callout)
                        Spacer()
                        Button("Move Duplicates Apart") { m.separateDuplicates() }
                    }
                    Flow(spacing: 6, lineSpacing: 6) {
                            ForEach(m.clashGroups, id: \.number) { g in
                                Button { jump(to: g) } label: {
                                    Text("\(g.type == .color ? String(localized: "Color") : "Beam") \(g.number): " + g.palettes.map(\.label).joined(separator: " and "))
                                        .font(.system(size: Theme.fSmall)).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(Color.black.opacity(0.35)))
                                }.buttonStyle(.plain)
                            }
                        }
                }
                .foregroundStyle(.white).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.75))
            }
            if m.selected.isEmpty {
                Text("Nothing selected yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    grid(clashes)
                    rail
                }
                tabs
            }
        }
        .background(Theme.well)
        .onDeleteKey { requestDelete(deleteTargets(nil)) }
        .alert("Delete \(pendingDelete.count) Palettes?", isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })) {
            Button("Delete", role: .destructive) { delete(pendingDelete) }
            Button("Cancel", role: .cancel) { pendingDelete = [] }
        } message: {
            Text(pendingCues > 0 ? "Removes \(pendingCues) rig check cue\(pendingCues == 1 ? "" : "s")." : "")
        }
        .onAppear { settle() }
        .onChange(of: type) { _ in settle(); sel = []; page = nil }
        .onChange(of: m.selected.count) { _ in settle() }
    }

    /// Shows the clashing number: switches to its type and page and selects the palettes involved.
    private func jump(to g: (type: PaletteType, number: String, palettes: [Palette])) {
        type = g.type
        DispatchQueue.main.async {   // after the type change has reset the page and selection
            page = (Int(Double(g.number) ?? 0)) / pageSize
            sel = Set(g.palettes.map(\.slot)); anchor = g.palettes.first?.slot; scrollTarget = g.number
        }
    }

    /// Land on a page that actually has something in it.
    private func settle() {
        if ofType.isEmpty, type == .color, m.selected.contains(where: { $0.type == .beam }) { type = .beam }
        else if ofType.isEmpty, type == .beam, m.selected.contains(where: { $0.type == .color }) { type = .color }
    }

    // MARK: grid

    private func grid(_ clashes: Set<String>) -> some View {
        GeometryReader { geo in
            let bank = 5, gap: CGFloat = 3, bankGap: CGFloat = 12, minTile: CGFloat = 46
            let avail = geo.size.width - 24
            let banksAcross = max(1, Int((avail + bankGap) / (CGFloat(bank) * (minTile + gap) - gap + bankGap)))
            let cols = banksAcross * bank
            let tileW = (avail - CGFloat(banksAcross - 1) * bankGap - CGFloat(cols - banksAcross) * gap) / CGFloat(cols)
            let all = visible
            let rows = stride(from: 0, to: all.count, by: cols).map { Array(all[$0..<min($0 + cols, all.count)]) }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: gap + 1) {
                    ForEach(rows.indices, id: \.self) { r in
                        HStack(alignment: .top, spacing: bankGap) {
                            ForEach(Array(stride(from: 0, to: rows[r].count, by: bank)), id: \.self) { s in
                                let chunk = rows[r][s..<min(s + bank, rows[r].count)]
                                VStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 1).fill(Theme.raised).frame(width: CGFloat(chunk.count) * tileW + CGFloat(chunk.count - 1) * gap, height: 4)
                                        .contentShape(Rectangle().inset(by: -4))
                                        .onTapGesture { selectBank(chunk) }
                                    HStack(spacing: gap) {
                                        ForEach(chunk) { c in
                                            tile(c, clash: clashes.contains(type.rawValue + c.number) || (!c.palettes.isEmpty && m.existing(type, c.number) != nil)).frame(width: tileW, height: 62).id(c.number)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }.padding(12)
            }
            .onChange(of: scrollTarget) { t in
                guard let t else { return }
                DispatchQueue.main.async { withAnimation { proxy.scrollTo(t, anchor: .center) }; scrollTarget = nil }
            }
            }
        }
    }

    @ViewBuilder private func tile(_ c: Cell, clash: Bool) -> some View {
        let p = c.palettes.first
        let held = m.existing(type, c.number)
        ZStack {
            RoundedRectangle(cornerRadius: Theme.cr).fill(p == nil ? (held == nil ? Theme.well : Theme.raised) : (type == .beam ? navy : slate))
            if p == nil, let held {
                VStack(spacing: 0) {
                    Text(held).font(.system(size: Theme.fMicro)).foregroundStyle(Theme.inkFaint).multilineTextAlignment(.center).lineLimit(3).padding(.horizontal, 3).padding(.top, 6)
                    Spacer(minLength: 0)
                }
            }
            if let p {
                VStack(spacing: 0) {
                    if editing == c.number {
                        TextField("", text: $draft, onCommit: { commitRename(p) })
                            .textFieldStyle(.plain).font(.system(size: Theme.fCaption)).multilineTextAlignment(.center)
                            .padding(2).background(Color.black.opacity(0.6)).cornerRadius(2)
                            .padding(.horizontal, 2).padding(.top, 4)
                            .onExitKey { editing = nil }
                    } else {
                        Text(p.label).font(.system(size: Theme.fCaption)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
                            .padding(.horizontal, 3).padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
                if case .rgb(let r, let g, let b)? = p.thumb {
                    Triangle().fill(Color(red: r, green: g, blue: b)).frame(width: 18, height: 18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                } else if case .gobo(let k)? = p.thumb, let img = m.images[k] {
                    Image(platformImage: img).resizable().scaledToFit().frame(width: 20, height: 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(2)
                }
                if c.palettes.count > 1 {
                    Text("×\(c.palettes.count)").font(.system(size: Theme.fCaption, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 3).background(Capsule().fill(Color.red))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(2)
                }
            }
            Text(c.number).font(.system(size: Theme.fCaption, weight: .semibold).monospacedDigit())
                .foregroundStyle(p == nil ? Theme.inkDim : Theme.inkDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.horizontal, 4).padding(.bottom, 2)
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(clash ? Color.red : (p.map { sel.contains($0.slot) } == true ? Color.orange : (hover == c.number ? Color.white : Color.clear)), lineWidth: 2))
        .contentShape(Rectangle())
        .help(c.palettes.count > 1 ? "Number \(c.number) is used by: " + c.palettes.map(\.label).joined(separator: ", ") : "")
        .onTapGesture(count: 2) { if let p = c.palettes.first { sel = [p.slot]; draft = p.label; editing = c.number } }
        .onTapGesture { if editing != c.number { editing = nil }; click(c) }
        .onDrag { dragStart(c) }
        .contextMenu {
            let targets = deleteTargets(c)
            Button(targets.count > 1 ? "Delete \(targets.count) Palettes" : "Delete", role: .destructive) { requestDelete(targets) }.disabled(targets.isEmpty)
        }
        .onDrop(of: [.text], isTargeted: hoverBinding(c.number)) { _ in
            move(to: c.number, push: Platform.optionDown); return true
        }
        .help(tipText(c))
    }

    private func hoverBinding(_ n: String) -> Binding<Bool> {
        Binding(get: { hover == n }, set: { on in if on { hover = n } else if hover == n { hover = nil } })
    }

    private func tipText(_ c: Cell) -> String {
        if c.palettes.isEmpty {
            if let held = m.existing(type, c.number) { return "Palette \(c.number) is already in the show: \(held)" }
            return "Palette \(c.number): unused"
        }
        return c.palettes.map { "\($0.label)\n\(m.detail($0))" }.joined(separator: "\n\n")
    }

    // MARK: right-hand rail (like Eos's Beam / Color palette page buttons)

    private var rail: some View {
        VStack(spacing: 10) {
            Button {
                type = type == .color ? .beam : .color
                sel = []; page = nil
            } label: {
                VStack(spacing: 1) {
                    Text(type == .color ? String(localized: "Color") : "Beam").font(.system(size: Theme.fBody, weight: .semibold))
                    Text("Palettes").font(.system(size: Theme.fSmall))
                    Text("\(ofType.count)").font(.system(size: Theme.fCaption)).foregroundStyle(.secondary)
                }.frame(width: 76, height: 54)
            }.buttonStyle(EosKey())
            Button { flexi.toggle() } label: {
                Text("Flexi").font(.system(size: Theme.fBody, weight: .semibold)).frame(width: 76, height: 28)
                    .foregroundStyle(flexi ? Color.black : Color.primary)
                    .background(RoundedRectangle(cornerRadius: Theme.crTiny).fill(flexi ? Theme.accent : Color.clear))
            }.buttonStyle(EosKey())
            Button { jumping = true } label: {
                Text("Jump To").font(.system(size: Theme.fBody, weight: .semibold)).frame(width: 76, height: 28)
            }.buttonStyle(EosKey())
            .popover(isPresented: $jumping, arrowEdge: .leading) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Number or Name", text: $jumpText, onCommit: { jumpTo(jumpText) }).textFieldStyle(.roundedBorder).frame(width: 190)
                    HStack { Spacer(); Button("Go") { jumpTo(jumpText) }.keyboardShortcut(.defaultAction) }
                }.padding(12)
            }
            stepper(up: true)
            stepper(up: false)
            if !m.numberOverride.isEmpty {
                Button("Reset") { m.numberOverride = [:]; sel = [] }.buttonStyle(EosKey())
            }
            Spacer()
        }.padding(10).frame(width: 98)
    }

    /// Shows a page of 100; in Flexi, scrolls to the first palette in that range.
    private func goPage(_ pg: Int) {
        page = pg
        if flexi, let first = flexiCells.first(where: { $0.whole / pageSize >= pg }) { scrollTarget = first.number }
    }

    private func stepper(up: Bool) -> some View {
        let idx = pages.firstIndex(of: curPage) ?? 0
        let target = up ? idx - 1 : idx + 1
        return Button { if pages.indices.contains(target) { goPage(pages[target]) } } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down").font(.title3).frame(width: 76, height: 44)
        }.buttonStyle(EosKey()).disabled(!pages.indices.contains(target))
    }

    // MARK: bottom page tabs

    private var tabs: some View {
        Flow(spacing: 4, lineSpacing: 4) {
                ForEach(pages, id: \.self) { pg in
                    let n = ofType.filter { whole($0).map { $0 / pageSize == pg } ?? false }.count
                    Button { goPage(pg) } label: {
                        Text("\(pg * pageSize)–\(pg * pageSize + pageSize - 1)  ·  \(n)")
                            .font(.system(size: Theme.fSmall, weight: pg == curPage ? .semibold : .regular))
                            .foregroundStyle(pg == curPage ? Color.orange : Theme.inkDim)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(pg == curPage ? Theme.raised : Theme.well))
                    }.buttonStyle(.plain)
                    .onDrop(of: [.text], isTargeted: Binding(get: { tabHover == pg }, set: { on in
                        if on {
                            tabHover = pg
                            // Hold a drag over a tab and the grid switches to that page, so the palettes can be dropped where you want them.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { if tabHover == pg, page != pg { goPage(pg) } }
                        } else if tabHover == pg { tabHover = nil }
                    })) { _ in tabHover = nil; return false }   // tabs only switch page while hovered; dropping on one never moves anything
                }
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
