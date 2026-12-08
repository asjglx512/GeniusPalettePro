import SwiftUI
import UniformTypeIdentifiers

/// What an archived record is. The raw `$` kind is how Eos names it in an ASCII file.
enum ArchiveKind: String, Codable, CaseIterable, Identifiable {
    case macro, color, beam, intensity, focus, preset, cue
    var id: String { rawValue }
    var record: String {
        switch self {
        case .macro: return "MacroDef"
        case .color: return "ColorPalette"
        case .beam: return "BeamPalette"
        case .intensity: return "IntensPalette"
        case .focus: return "FocusPalette"
        case .preset: return "Preset"
        case .cue: return "Cue"
        }
    }
    var title: String {
        switch self {
        case .macro: return "Macros"
        case .color: return String(localized: "Color Palettes")
        case .beam: return "Beam Palettes"
        case .intensity: return "Intensity Palettes"
        case .focus: return "Focus Palettes"
        case .preset: return "Presets"
        case .cue: return "Cues"
        }
    }
    static func from(record: String) -> ArchiveKind? { allCases.first { $0.record == record } }
}

/// One record kept from an Eos show: the original ASCII lines are stored untouched so it goes back exactly as it came out.
struct ArchiveItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ArchiveKind
    var number: String
    var label: String
    var lines: [String]
    var source: String
    var ticked = false

    /// Same record, ignoring where it sits: used to spot something already archived.
    var fingerprint: String { kind.rawValue + "|" + (kind == .cue ? lines : Array(lines.dropFirst())).joined(separator: "\n") }
}

@MainActor
final class ArchiveStore: ObservableObject {
    static let shared = ArchiveStore()
    static var pending: (items: [ArchiveItem], name: String)?   // read from a file dropped on the Archive page
    @Published var items: [ArchiveItem] = []

    func items(_ k: ArchiveKind) -> [ArchiveItem] {
        items.filter { $0.kind == k }.sorted { (Double($0.number) ?? 0) < (Double($1.number) ?? 0) }
    }

    func isKnown(_ i: ArchiveItem) -> Bool { items.contains { $0.fingerprint == i.fingerprint } }

    @discardableResult
    func add(_ found: [ArchiveItem]) -> Int {
        let r = Self.merged(items, found)
        items = r.items
        return r.added
    }

    /// The same, with the number crunching done off the main thread so a big import doesn't freeze the window.
    func addInBackground(_ found: [ArchiveItem]) async -> Int {
        let current = items
        let r = await Task.detached(priority: .userInitiated) { Self.merged(current, found) }.value
        items = r.items
        return r.added
    }

    /// Which of these are already archived. Built once from a fingerprint set, so it stays quick with thousands of records.
    nonisolated static func knownIDs(_ found: [ArchiveItem], in current: [ArchiveItem]) -> Set<UUID> {
        let prints = Set(current.map(\.fingerprint))
        return Set(found.filter { prints.contains($0.fingerprint) }.map(\.id))
    }

    nonisolated static func merged(_ current: [ArchiveItem], _ found: [ArchiveItem]) -> (items: [ArchiveItem], added: Int) {
        var items = current
        var prints = Set(items.map(\.fingerprint))
        func key(_ i: ArchiveItem) -> String { i.kind.rawValue + "|" + i.number + "|" + i.label }
        var at: [String: Int] = [:]
        for (k, i) in items.enumerated() { at[key(i)] = k }
        var n = 0
        for var i in found {
            let fp = i.fingerprint
            if prints.contains(fp) { continue }
            i.ticked = false
            // An earlier, shorter copy of the same record (read before the reader kept whole records) is replaced.
            if let k = at[key(i)], items[k].lines.count < i.lines.count { items[k] = i } else { at[key(i)] = items.count; items.append(i) }
            prints.insert(fp); n += 1
        }
        return (items, n)
    }

    // MARK: Reading an Eos ASCII export

    /// Pulls every macro, palette and preset record out of an Eos ASCII file.
    nonisolated static func parse(text: String, source: String) -> [ArchiveItem] {
        var out: [ArchiveItem] = []
        var cur: [String] = []
        var kind: ArchiveKind?
        func flush() {
            defer { cur = []; kind = nil }
            while let l = cur.last, l.trimmingCharacters(in: .whitespaces).isEmpty { cur.removeLast() }
            guard let kind, let head = cur.first else { return }
            let number = head.split(separator: " ", omittingEmptySubsequences: true).dropFirst().first.map(String.init) ?? ""
            var label = ""
            let list = kind == .cue ? (head.split(separator: " ", omittingEmptySubsequences: true).dropFirst(2).first.map(String.init) ?? "") : ""
            for l in cur.dropFirst() {
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("Text ") { label = String(t.dropFirst(5)); break }
                if t == "Text" { break }
            }
            if kind == .cue { label = "List \(list): " + label }
            out.append(ArchiveItem(kind: kind, number: number, label: label, lines: cur, source: source))
        }
        for raw in text.components(separatedBy: .newlines) {
            if raw.hasPrefix("Cue ") { flush(); kind = .cue; cur = [raw]; continue }
            if raw.hasPrefix("$"), !raw.hasPrefix("$$") {
                flush()
                let word = raw.dropFirst().prefix { !$0.isWhitespace }
                if let k = ArchiveKind.from(record: String(word)) { kind = k; cur = [raw] }
                continue
            }
            guard kind != nil else { continue }
            if raw.first == " " { cur.append(raw) } else { flush() }   // blank " " lines sit inside a record (Eos puts one after the Text line)
        }
        flush()
        return out
    }

    // MARK: Putting records back

    // MARK: Copy to show

    enum Clash: String, CaseIterable, Identifiable { case skip = "Skip It", free = "Use the Next Free Number"; var id: String { rawValue } }
    enum Status: Equatable { case new, same, taken(String), moved(Int) }
    struct Row: Identifiable { var id: UUID { item.id }; var item: ArchiveItem; var number: Int; var status: Status
        var copies: Bool { if case .new = status { return true }; if case .moved = status { return true }; return false } }

    private func macroOf(_ i: ArchiveItem, _ lib: MacroLibrary) -> MacroItem? {
        lib.parse(text: (i.lines + [" "]).joined(separator: "\n")).first
    }

    /// Works out what copying would do without touching the show. Nothing already in the show is ever replaced.
    func plan(_ picked: [ArchiveItem], starts: [ArchiveKind: Int], clash: Clash, macros: MacroLibrary?, rig: RigCheckModel?) -> [Row] {
        var rows: [Row] = []
        for k in ArchiveKind.allCases where k != .cue {   // cues are exported, not copied into the show
            let list = picked.filter { $0.kind == k }.sorted { (Double($0.number) ?? 0) < (Double($1.number) ?? 0) }
            guard let low = list.compactMap({ Double($0.number) }).min() else { continue }
            let delta = starts[k].map { $0 - Int(low) } ?? 0
            var used = Set<Int>()
            func taken(_ n: Int) -> String? {
                if k == .macro { return macros?.items.first { $0.number == n }.map { $0.name.isEmpty ? "Untitled" : $0.name } ?? (used.contains(n) ? "Chosen Above" : nil) }
                return rig?.presets.first { $0.cat == RigPreset.cat(of: k) && $0.number == n }.map { $0.label.isEmpty ? "Untitled" : $0.label } ?? (used.contains(n) ? "Chosen Above" : nil)
            }
            for i in list {
                let want = (Int(Double(i.number) ?? 0)) + delta
                if k == .macro, let lib = macros, let mi = macroOf(i, lib), lib.items.contains(where: { $0.number == want && $0.name == mi.name && $0.contents == mi.contents }) {
                    rows.append(Row(item: i, number: want, status: .same)); continue
                }
                if k != .macro, let r = rig?.presets.first(where: { $0.cat == RigPreset.cat(of: k) && $0.number == want && $0.label == i.label }) { _ = r
                    rows.append(Row(item: i, number: want, status: .same)); continue
                }
                if let who = taken(want) {
                    if clash == .skip { rows.append(Row(item: i, number: want, status: .taken(who))); continue }
                    var n = want + 1
                    while taken(n) != nil { n += 1 }
                    used.insert(n); rows.append(Row(item: i, number: n, status: .moved(want))); continue
                }
                used.insert(want); rows.append(Row(item: i, number: want, status: .new))
            }
        }
        return rows
    }

    /// Adds the rows that copy. Returns how many were added.
    func copy(_ rows: [Row], macros: MacroLibrary?, rig: RigCheckModel?) -> Int {
        var n = 0
        for r in rows where r.copies {
            if r.item.kind == .macro {
                guard let lib = macros, var mi = macroOf(r.item, lib) else { continue }
                mi.number = r.number; mi.include = false
                lib.items.append(mi); n += 1
            } else if let rig {
                var card = RigPreset(number: r.number, label: r.item.label)
                switch r.item.kind {
                case .focus: card.focus = true
                case .color: card.group = "colour"
                case .beam: card.group = "beam"
                case .intensity: card.group = "intensity"
                default: break
                }
                rig.presets.append(card); n += 1
            }
        }
        return n
    }

    private static func fmt(_ v: Double) -> String {
        let s = String(format: "%.2f", v)
        return s.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    /// ASCII records for the ticked items. Where a start number is given for a kind, that kind's items keep their spacing
    /// but shift so the lowest one lands on the start number.
    nonisolated static func listOf(_ i: ArchiveItem) -> String { i.lines.first?.split(separator: " ", omittingEmptySubsequences: true).dropFirst(2).first.map(String.init) ?? "" }

    static func records(of picked: [ArchiveItem], starts: [ArchiveKind: Int]) -> [String] {
        var out: [String] = []
        for k in ArchiveKind.allCases {
            let list = picked.filter { $0.kind == k }.sorted { (Double($0.number) ?? 0) < (Double($1.number) ?? 0) }
            guard let low = list.compactMap({ Double($0.number) }).min() else { continue }
            let delta = starts[k].map { Double($0) - low }
            var lastList = ""
            for i in list.sorted(by: { (listOf($0), Double($0.number) ?? 0) < (listOf($1), Double($1.number) ?? 0) }) {
                var lines = i.lines
                if k == .cue {
                    // Each cue goes in under its own cue list, as Eos writes them.
                    let l = listOf(i)
                    if let delta, let n = Double(i.number) { lines[0] = "Cue \(Self.fmt(n + delta)) \(l)" }
                    if l != lastList { out += ["$CueList \(l)", " "]; lastList = l }
                } else if let delta, let n = Double(i.number) { lines[0] = "$\(k.record) \(Self.fmt(n + delta))" }
                out += lines + [" "]
            }
        }
        return out
    }

    static let header = ["Ident 3:0", "Manufacturer ETC", "Console Eos", "$$Format 3.20", "$$Title Genius Palette Pro archive", " "]

    // MARK: Bundles

    private struct Bundle: Codable { var gppArchive = 1; var items: [ArchiveItem] }

    func bundleData(_ list: [ArchiveItem]) throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(Bundle(items: list.map { var i = $0; i.ticked = false; return i }))
    }

    /// Reads archive items from an ASCII file, an archive bundle, or another show's `.gpp`.
    nonisolated static func read(url: URL) throws -> [ArchiveItem] {
        let data = try Data(contentsOf: url)
        switch url.pathExtension.lowercased() {
        case "asc", "txt":
            return parse(text: String(decoding: data, as: UTF8.self), source: url.deletingPathExtension().lastPathComponent)
        case "gpp", "autopalette":
            let p = try JSONDecoder().decode(ProjectFile.self, from: data)
            return p.archive ?? []
        default:
            return try JSONDecoder().decode(Bundle.self, from: data).items
        }
    }
}

extension UTType { static var gppArchive: UTType { UTType(filenameExtension: "gppa", conformingTo: .json) ?? .json } }

extension Notification.Name {
    static let archiveImport = Notification.Name("archiveImport")
    static let archiveExport = Notification.Name("archiveExport")
}

extension ArchiveKind {}
enum ArchiveWizardKind: String, Identifiable { case importing, exporting; var id: String { rawValue } }

// MARK: - Shared pieces

/// Type tabs: one pill per kind that has something in it.
struct ArchiveTypeTabs: View {
    @Binding var kind: ArchiveKind
    let counts: [ArchiveKind: Int]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(ArchiveKind.allCases.filter { (counts[$0] ?? 0) > 0 }) { k in
                let on = kind == k
                Button { kind = k } label: {
                    HStack(spacing: 5) {
                        Text(k.short).font(.system(size: Theme.fBody, weight: .semibold)).lineLimit(1).fixedSize()
                        Text("\(counts[k] ?? 0)").font(.system(size: Theme.fSmall)).opacity(0.7).lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(on ? Theme.onAccent : Theme.inkDim)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(on ? Theme.accent : Color.clear))
                }.buttonStyle(.plain)
            }
        }
        .padding(3).background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well))
    }
}

extension ArchiveKind {
    var short: String {
        switch self {
        case .macro: return "Macros"
        case .color: return String(localized: "Color")
        case .beam: return "Beam"
        case .intensity: return "Intensity"
        case .focus: return "Focus"
        case .preset: return "Presets"
        case .cue: return "Cues"
        }
    }
}

struct ArchiveSearch: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
            TextField("Search", text: $text).textFieldStyle(.plain).frame(width: 150)
        }.padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well))
    }
}

/// A picker over a list of archive items, split by type, with optional ticking.
struct ArchiveItemList: View {
    let items: [ArchiveItem]
    @Binding var chosen: Set<UUID>
    var ticking = true
    var known: (ArchiveItem) -> Bool = { _ in false }
    var trailing: AnyView? = nil
    var delete: ((ArchiveItem) -> Void)? = nil
    @State private var kind: ArchiveKind = .macro
    @State private var search = ""

    private var counts: [ArchiveKind: Int] { Dictionary(grouping: items, by: \.kind).mapValues(\.count) }
    private var list: [ArchiveItem] {
        items.filter { $0.kind == kind && (search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) || $0.number.contains(search)) }
            .sorted { (Double($0.number) ?? 0) < (Double($1.number) ?? 0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ArchiveTypeTabs(kind: $kind, counts: counts)
                Spacer()
                if ticking {
                    Button("All") { for i in list where !known(i) { chosen.insert(i.id) } }.controlSize(.small)
                        .simultaneousGesture(TapGesture(count: 2).onEnded { for i in items where !known(i) { chosen.insert(i.id) } })   // double-click: every tab
                    Button("None") { for i in list { chosen.remove(i.id) } }.controlSize(.small)
                }
                ArchiveSearch(text: $search)
                if let trailing { trailing }
            }.padding(.horizontal, 16).padding(.vertical, 10)
            Divider().overlay(Theme.hairline)
            HStack(spacing: 12) {
                if ticking { Color.clear.frame(width: 22, height: 1) }
                Text("Number").frame(width: 64, alignment: .trailing)
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Show").frame(width: 260, alignment: .leading)
                if delete != nil { Color.clear.frame(width: 18, height: 1) }
            }
            .font(.system(size: Theme.fSmall, weight: .semibold)).foregroundStyle(Theme.inkDim)
            .padding(.horizontal, 20).frame(height: 28).background(Theme.well.opacity(0.5))
            Divider().overlay(Theme.hairline)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { n, i in
                        let dup = known(i)
                        let on = chosen.contains(i.id)
                        HStack(spacing: 12) {
                            if ticking {
                                Toggle("", isOn: Binding(get: { on }, set: { if $0 { chosen.insert(i.id) } else { chosen.remove(i.id) } }))
                                    .labelsHidden().checkbox().disabled(dup).frame(width: 22)
                            }
                            Text(i.number).font(.system(size: Theme.fLabel).monospacedDigit()).foregroundStyle(Theme.inkDim).frame(width: 64, alignment: .trailing)
                            Text(i.label.isEmpty ? "Untitled" : i.label).font(.system(size: Theme.fLabel)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(dup ? "Already Archived" : i.source).font(.system(size: Theme.fBody)).foregroundStyle(Theme.inkFaint).lineLimit(1).frame(width: 260, alignment: .leading)
                            if let delete { Button { delete(i) } label: { Image(systemName: "trash").accessibilityLabel("Delete From Archive") }.buttonStyle(.plain).foregroundStyle(Theme.inkFaint).frame(width: 18) }
                        }
                        .padding(.horizontal, 20).frame(height: 32)
                        .background(on ? Theme.accent.opacity(0.14) : (n % 2 == 1 ? Theme.wash(0.04) : Color.clear))
                        .opacity(dup ? 0.5 : 1)
                        .contentShape(Rectangle())
                        .onTapGesture { if ticking && !dup { if on { chosen.remove(i.id) } else { chosen.insert(i.id) } } }
                    }
                    if list.isEmpty { Text("No Matches").foregroundStyle(Theme.inkDim).padding(20) }
                }
            }
        }
        .onAppear { if let f = ArchiveKind.allCases.first(where: { (counts[$0] ?? 0) > 0 }), (counts[kind] ?? 0) == 0 { kind = f } }
    }
}

struct WizardSteps: View {
    let titles: [String]
    let at: Int
    var onSelect: ((Int) -> Void)? = nil     // makes the steps clickable
    var body: some View {
        HStack(spacing: 6) {
            ForEach(titles.indices, id: \.self) { i in
                Text(titles[i]).font(.system(size: Theme.fBody, weight: i == at ? .semibold : .regular))
                    .foregroundStyle(i == at ? Theme.onAccent : (i < at ? Theme.accent : Theme.inkDim))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Capsule().fill(i == at ? Theme.accent : Theme.well))
                    .contentShape(Capsule())
                    .onTapGesture { onSelect?(i) }
            }
            Spacer()
        }
    }
}

// MARK: - The Archive page

struct ArchiveView: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject private var store = ArchiveStore.shared
    @State private var picked: Set<UUID> = []
    @State private var dropTargeted = false
    @State private var copied: Int?
    @State private var copying = false
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(spacing: 0) {
            if store.items.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: dropTargeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                        .font(.system(size: 54, weight: .light))
                        .foregroundStyle(dropTargeted ? Theme.accent : Theme.inkFaint)
                        .scaleEffect(dropTargeted ? 1.12 : 1)
                    #if canImport(AppKit)
                    Text("Drop an Eos ASCII Here").font(.title2.weight(.semibold))
                    #else
                    Text("Tap to Import an Eos ASCII").font(.title2.weight(.semibold))
                    #endif
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: Theme.crLarge).fill(dropTargeted ? Theme.accent.opacity(0.08) : Theme.well.opacity(0.4)))
                .overlay(RoundedRectangle(cornerRadius: Theme.crLarge).strokeBorder(dropTargeted ? Theme.accent : Theme.hairline, style: StrokeStyle(lineWidth: 2, dash: [9, 7])))
                .padding(28)
                .contentShape(Rectangle())
                .onTapGesture { NotificationCenter.default.post(name: .archiveImport, object: nil) }
                .animation(.easeOut(duration: 0.15), value: dropTargeted)
            } else {
                ArchiveItemList(items: store.items, chosen: $picked, ticking: true, trailing: AnyView(
                    Button { NotificationCenter.default.post(name: .archiveImport, object: nil) } label: { Label("Import", systemImage: "square.and.arrow.down") }
                        .buttonStyle(EosKeyGrand()).fixedSize()
                )) { i in
                    undo?.remember("Delete From Archive", on: store, was: store.items, now: { store.items }, apply: { store.items = $0 })
                    store.items.removeAll { $0.id == i.id }; picked.remove(i.id)
                }
                Divider().overlay(Theme.hairline)
                HStack {
                    Text(copied.map { "\($0) Copied to the Show" } ?? "\(picked.count) Chosen").foregroundStyle(Theme.inkDim)
                    Spacer()
                    Button { copying = true } label: { Text("Copy to Show").frame(width: 130) }
                        .buttonStyle(EosKeyPrimary()).disabled(picked.isEmpty).fixedSize()
                }.padding(16)
            }
        }
        .onChange(of: picked) { _ in copied = nil }
        .sheet(isPresented: $copying) {
            CopyToShowWizard(given: store.items.filter { picked.contains($0.id) }) { n in copied = n; picked = [] }.environmentObject(m)
        }
        .overlay { if dropTargeted && !store.items.isEmpty { RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.accent, lineWidth: 3).padding(6).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    // Read in the background, as the wizard does, then hand the records to the wizard.
                    Task {
                        do {
                            let items = try await Task.detached(priority: .userInitiated) { try ArchiveStore.read(url: url) }.value
                            if items.isEmpty { m.setStatus("Nothing to archive in \(url.lastPathComponent)", error: true); return }
                            ArchiveStore.pending = (items, url.lastPathComponent)
                            NotificationCenter.default.post(name: .archiveImport, object: nil)
                        } catch { m.setStatus("Couldn't read \(url.lastPathComponent): \(error.localizedDescription) Check it is an Eos ASCII, a show or an archive file.", error: true) }
                    }
                }
            }
            return true
        }
    }
}

// MARK: - Import wizard

struct ArchiveImportWizard: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject private var store = ArchiveStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var found: [ArchiveItem] = []
    @State private var chosen: Set<UUID> = []
    @State private var picking: Source?
    @State private var fileName = ""
    @State private var known: Set<UUID> = []
    @State private var loading = false
    @State private var adding = false

    enum Source: Identifiable { case ascii, file; var id: Int { hashValue } }

    private var types: [UTType] {
        switch picking {
        case .ascii: return [UTType(filenameExtension: "asc") ?? .plainText, .plainText]
        default: return [AppModel.projectType, AppModel.legacyType, .gppArchive, .json]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Import to Archive").font(.title3.weight(.semibold))
                WizardSteps(titles: ["Source", "Choose", "Review"], at: step)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            Divider().overlay(Theme.hairline)
            Group {
                switch step {
                case 0: sourceStep
                case 1: ArchiveItemList(items: found, chosen: $chosen, known: { known.contains($0.id) })
                default: reviewStep
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            HStack {
                Text(step == 0 ? "" : "\(chosen.count) of \(found.count) Chosen").foregroundStyle(Theme.inkDim)
                Spacer()
                Button { dismiss() } label: { Text("Cancel").frame(width: 130) }.keyboardShortcut(.cancelAction).fixedSize()
                if step > 0 { Button { step -= 1 } label: { Text("Back").frame(width: 130) }.fixedSize() }
                if step == 1 { Button { step = 2 } label: { Text("Next").frame(width: 130) }.buttonStyle(EosKeyPrimary()).disabled(chosen.isEmpty).keyboardShortcut(.defaultAction).fixedSize() }
                if step == 2 {
                    Button {
                        adding = true
                        let picked = found.filter { chosen.contains($0.id) }
                        Task {
                            let n = await store.addInBackground(picked)
                            m.setStatus("Archived \(n) item\(n == 1 ? "" : "s")")
                            dismiss()
                        }
                    } label: { Text(adding ? "Adding…" : "Add to Archive").frame(width: 130) }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).fixedSize().disabled(adding)
                }
            }.padding(16)
        }
        .frame(width: 860, height: 620).background(Theme.bg).appearance()
        .overlay { if loading { ZStack { Color.black.opacity(0.35); ProgressView("Reading…").padding(24).background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel)) } } }
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }), allowedContentTypes: types) { r in read(r) }
        .onAppear {
            // A file dropped on the Archive page opens the wizard already read, at the choose step.
            if let p = ArchiveStore.pending { ArchiveStore.pending = nil; show(p.items, name: p.name) }
        }
    }

    private var sourceStep: some View {
        VStack(spacing: 10) {
            sourceRow("Eos ASCII Export", "Macros, palettes and presets from a show saved out of Eos", .ascii)
            sourceRow("Genius Palette Pro File", "A show, or an archive saved with Export", .file)
        }.padding(24).frame(maxWidth: 520)
    }

    private func sourceRow(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ s: Source) -> some View {
        Button { picking = s } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: Theme.fLabel, weight: .semibold))
                    Text(detail).font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.inkFaint)
            }
            .padding(14).background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    private func show(_ items: [ArchiveItem], name: String) {
        loading = true
        let current = store.items
        Task {
            let k = await Task.detached(priority: .userInitiated) { ArchiveStore.knownIDs(items, in: current) }.value
            found = items; fileName = name; known = k
            chosen = []; step = 1; loading = false
        }
    }

    private func read(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        loading = true
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let items = try await Task.detached(priority: .userInitiated) { try ArchiveStore.read(url: url) }.value
                if items.isEmpty { m.setStatus("Nothing to archive in \(url.lastPathComponent)", error: true); loading = false; return }
                show(items, name: url.lastPathComponent)
            } catch { loading = false; m.setStatus("Couldn't read \(url.lastPathComponent): \(error.localizedDescription) Check it is an Eos ASCII, a show or an archive file.", error: true) }
        }
    }

    private var reviewStep: some View {
        let picked = found.filter { chosen.contains($0.id) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(fileName).font(.system(size: Theme.fBody)).foregroundStyle(Theme.inkDim)
            ForEach(ArchiveKind.allCases) { k in
                let n = picked.filter { $0.kind == k }.count
                if n > 0 { HStack { Text(k.title); Spacer(); Text("\(n)").foregroundStyle(Theme.inkDim) }.font(.system(size: Theme.fLabel)) }
            }
            Divider().overlay(Theme.hairline)
            HStack { Text("Total").fontWeight(.semibold); Spacer(); Text("\(picked.count)") }.font(.system(size: Theme.fLabel))
        }.padding(24).frame(maxWidth: 420).frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Export wizard

struct ArchiveExportWizard: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject private var store = ArchiveStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var chosen: Set<UUID> = []
    @State private var ascii = true
    @State private var starts: [ArchiveKind: Int?] = [:]

    private var picked: [ArchiveItem] { store.items.filter { chosen.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Export from Archive").font(.title3.weight(.semibold))
                WizardSteps(titles: ["Choose", "Format", "Export"], at: step)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            Divider().overlay(Theme.hairline)
            Group {
                switch step {
                case 0: ArchiveItemList(items: store.items, chosen: $chosen)
                case 1: formatStep
                default: summary
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            HStack {
                Text("\(chosen.count) Chosen").foregroundStyle(Theme.inkDim)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).fixedSize()
                if step > 0 { Button("Back") { step -= 1 }.fixedSize() }
                if step < 2 { Button("Next") { step += 1 }.buttonStyle(EosKeyPrimary()).disabled(chosen.isEmpty).keyboardShortcut(.defaultAction).fixedSize() }
                else { Button("Export") { export() }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).fixedSize() }
            }.padding(16)
        }
        .frame(width: 860, height: 620).background(Theme.bg).appearance()
    }

    private var formatStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                choiceRow("Eos ASCII (.asc)", "Merge into a show on the console", on: ascii) { ascii = true }
                Divider().overlay(Theme.hairline)
                choiceRow("Archive Bundle (.gppa)", "Import into another Genius Palette Pro show", on: !ascii) { ascii = false }
            }
            .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline, lineWidth: 1))
            if ascii {
                Text("Start At").font(.system(size: Theme.fBody, weight: .semibold)).foregroundStyle(Theme.inkDim)
                VStack(spacing: 0) {
                    ForEach(ArchiveKind.allCases.filter { k in picked.contains { $0.kind == k } }) { k in
                        let lowest = picked.filter { $0.kind == k }.compactMap { Double($0.number) }.min() ?? 0
                        HStack {
                            Text(k.title).font(.system(size: Theme.fLabel))
                            Spacer()
                            TextField("Keep \(Int(lowest))", value: Binding(get: { starts[k] ?? nil }, set: { starts[k] = $0 }), format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder).frame(width: 100).multilineTextAlignment(.trailing)
                        }.padding(.horizontal, 14).padding(.vertical, 8)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline, lineWidth: 1))
            }
            Spacer()
        }.padding(24).frame(maxWidth: 520)
    }

    private func choiceRow(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.accent : Theme.inkFaint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: Theme.fLabel))
                    Text(detail).font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim)
                }
                Spacer()
            }.padding(14).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(ArchiveKind.allCases) { k in
                let list = picked.filter { $0.kind == k }
                if !list.isEmpty {
                    let low = list.compactMap { Double($0.number) }.min()
                    let s = ascii ? (starts[k] ?? nil) : nil
                    HStack {
                        Text(k.title)
                        Spacer()
                        Text(s != nil && low != nil ? "\(list.count), from \(s!)" : "\(list.count)").foregroundStyle(Theme.inkDim)
                    }.font(.system(size: Theme.fLabel))
                }
            }
            Divider().overlay(Theme.hairline)
            HStack { Text("Total").fontWeight(.semibold); Spacer(); Text("\(picked.count)") }.font(.system(size: Theme.fLabel))
        }.padding(24).frame(maxWidth: 420).frame(maxHeight: .infinity, alignment: .top)
    }

    private func export() {
        if ascii {
            let text = (ArchiveStore.header + ArchiveStore.records(of: picked, starts: starts.compactMapValues { $0 })).joined(separator: "\n")
            let names: [ArchiveKind: String] = [.macro: "Macros", .color: "Color Palette", .beam: "Beam Palette", .intensity: "Intensity Palette", .focus: "Focus Palette", .preset: "Presets", .cue: "Cues"]
            m.save(text, name: "\(m.baseName)_Archive.asc", type: UTType(filenameExtension: "asc") ?? .plainText,
                   imports: ArchiveKind.allCases.filter { k in picked.contains { $0.kind == k } }.compactMap { names[$0] })
        } else {
            let data = try? store.bundleData(picked)
            Dialog.save(name: "\(m.baseName) Archive.gppa", types: [.gppArchive]) { url in
                do { try data!.write(to: url, options: .atomic); m.setStatus("Saved \(url.lastPathComponent)") }
                catch { m.setStatus(error.localizedDescription, error: true) }
            }
        }
        dismiss()
    }
}

// MARK: - Copy to Show wizard

struct CopyToShowWizard: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject private var store = ArchiveStore.shared
    @Environment(\.dismiss) private var dismiss
    var pickFrom: ArchiveKind? = nil          // opened from a page: start by choosing what to copy
    var given: [ArchiveItem] = []             // opened from the Archive page: already chosen
    let done: (Int) -> Void
    @State private var step = 0
    @State private var chosen: Set<UUID> = []
    private var lead: Int { pickFrom == nil ? 0 : 1 }
    private var items: [ArchiveItem] { pickFrom == nil ? given : store.items.filter { chosen.contains($0.id) } }
    @State private var starts: [ArchiveKind: String] = [:]
    @State private var clash: ArchiveStore.Clash = .skip

    private var kinds: [ArchiveKind] { ArchiveKind.allCases.filter { k in k != .cue && items.contains { $0.kind == k } } }
    private var rows: [ArchiveStore.Row] {
        var s: [ArchiveKind: Int] = [:]
        for (k, v) in starts { if let n = Int(v.trimmingCharacters(in: .whitespaces)) { s[k] = n } }
        return store.plan(items, starts: s, clash: clash, macros: m.macros, rig: m.rig)
    }

    private func text(_ r: ArchiveStore.Row) -> (String, Color) {
        switch r.status {
        case .new: return ("New", Theme.accent)
        case .same: return ("Already in the Show", Theme.inkFaint)
        case .taken(let who): return ("Number Taken by \(who), Skipped", .orange)
        case .moved(let from): return ("Moved From \(from)", Theme.accent)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Copy to Show").font(.title3.weight(.semibold))
                WizardSteps(titles: (pickFrom == nil ? [] : ["Choose"]) + ["Numbers", "Review"], at: step, onSelect: { step = $0 })
            }.padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
            Divider().overlay(Theme.hairline)
            Group {
                if step < lead, let k = pickFrom {
                    ArchiveItemList(items: store.items.filter { $0.kind == k }, chosen: $chosen)
                } else if step == lead {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(kinds) { k in
                            HStack {
                                Text(k.title).frame(width: 170, alignment: .leading)
                                Text("\(items.filter { $0.kind == k }.count)").foregroundStyle(Theme.inkDim).frame(width: 50, alignment: .leading)
                                Spacer()
                                Text("Start At").foregroundStyle(Theme.inkDim)
                                TextField("Keep", text: Binding(get: { starts[k] ?? "" }, set: { starts[k] = $0 })).textFieldStyle(.roundedBorder).frame(width: 130).multilineTextAlignment(.trailing)
                            }
                        }
                        Divider().overlay(Theme.hairline)
                        HStack {
                            Text("If a Number Is Taken").frame(width: 170, alignment: .leading)
                            Picker("", selection: $clash) { ForEach(ArchiveStore.Clash.allCases) { Text($0.rawValue).tag($0) } }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 360)
                            Spacer()
                        }
                        Text("Nothing already in the show is replaced.").foregroundStyle(Theme.inkFaint).font(.callout)
                        Spacer()
                    }.padding(24)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { r in
                                let t = text(r)
                                HStack(spacing: 10) {
                                    Text("\(r.number)").font(.system(size: Theme.fBody).monospacedDigit()).foregroundStyle(Theme.inkDim).frame(width: 64, alignment: .trailing)
                                    Text(r.item.label.isEmpty ? "Untitled" : r.item.label).font(.system(size: Theme.fBody)).lineLimit(1)
                                    Spacer()
                                    Text(r.item.kind.title).font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkFaint)
                                    Text(t.0).font(.system(size: Theme.fSmall)).foregroundStyle(t.1).frame(width: 220, alignment: .trailing)
                                }.padding(.horizontal, 16).padding(.vertical, 5).opacity(r.copies ? 1 : 0.6)
                            }
                        }.padding(.vertical, 6)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            HStack {
                let n = rows.filter(\.copies).count
                Text(step < lead ? "\(chosen.count) Chosen" : step == lead ? "" : "\(n) to Copy, \(rows.count - n) Left Out").foregroundStyle(Theme.inkDim)
                Spacer()
                Button { dismiss() } label: { Text("Cancel").frame(width: 130) }.keyboardShortcut(.cancelAction).fixedSize()
                if step > 0 { Button { step -= 1 } label: { Text("Back").frame(width: 130) }.fixedSize() }
                if step < lead + 1 { Button { step += 1 } label: { Text("Next").frame(width: 130) }.buttonStyle(EosKeyPrimary()).disabled(items.isEmpty).keyboardShortcut(.defaultAction).fixedSize() }
                else {
                    Button { done(store.copy(rows, macros: m.macros, rig: m.rig)); dismiss() } label: { Text("Copy to Show").frame(width: 130) }
                        .buttonStyle(EosKeyPrimary()).disabled(n == 0).keyboardShortcut(.defaultAction).fixedSize()
                }
            }.padding(16)
        }
        .frame(width: 860, height: 620).background(Theme.bg).appearance()
    }
}
