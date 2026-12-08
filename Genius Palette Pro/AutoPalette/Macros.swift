import SwiftUI
import UniformTypeIdentifiers

/// One Eos macro, kept in the app's library. `contents` is the text Eos shows in the Macro Editor, one line per entry.
struct MacroItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var number: Int
    var name: String
    var mode: String? = nil          // "Foreground" or "Background"; nil leaves Eos's default
    var color: Int? = nil            // Eos macro colour number
    var contents: [String] = []
    var commands: [String] = []      // Eos's own command codes, kept while the contents are untouched
    var include = false              // ticked for the next export
    var isDivider: Bool { contents.isEmpty && name.hasPrefix("-") }
}

@MainActor
final class MacroLibrary: ObservableObject {
    @Published var items: [MacroItem] = [] { didSet { persist() } }
    private let file: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("AutoPalette", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("Macros.json")
        if let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode([MacroItem].self, from: d) { items = m }
        NotificationCenter.default.addObserver(forName: .newShow, object: nil, queue: .main) { [weak self] _ in self?.items = [] }   // a new show starts with no macros; the archive import fills them
    }

    private func persist() { if let d = try? JSONEncoder().encode(items) { try? d.write(to: file, options: .atomic) } }

    var ticked: [MacroItem] { items }

    /// Reads the `$MacroDef` records of an Eos ASCII export without adding them.
    func parseASC(url: URL) throws -> [MacroItem] { parse(text: try String(contentsOf: url, encoding: .utf8)) }

    func parse(text: String) -> [MacroItem] {
        var found: [MacroItem] = []
        var cur: MacroItem?
        func flush() { if let c = cur { found.append(c) }; cur = nil }
        for raw in text.components(separatedBy: .newlines) {
            if raw.hasPrefix("$MacroDef") {
                flush()
                cur = MacroItem(number: Int(raw.dropFirst(9).trimmingCharacters(in: .whitespaces)) ?? 0, name: "")
                continue
            }
            guard cur != nil else { continue }
            if raw.hasPrefix("$") || raw.hasPrefix("!") { flush(); continue }
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Text ") { cur!.name = String(line.dropFirst(5)) }
            else if line.hasPrefix("$$MacroMode") { cur!.mode = line.dropFirst(11).trimmingCharacters(in: .whitespaces) }
            else if line.hasPrefix("$$Data Color") {
                let v = line.dropFirst(12).split(separator: " ").first.flatMap { Int($0) }
                cur!.color = v
            }
            else if line.hasPrefix("$$MacroContents") { cur!.contents.append(String(line.dropFirst(15)).trimmingCharacters(in: .whitespaces)) }
            else if line.hasPrefix("$$MacroCommands") { cur!.commands.append(String(line.dropFirst(15)).trimmingCharacters(in: .whitespaces)) }
        }
        flush()
        return found
    }

    func isKnown(_ m: MacroItem) -> Bool { items.contains { $0.name == m.name && $0.contents == m.contents } }

    /// Adds the chosen macros, skipping ones already in the library. Returns how many were new.
    @discardableResult
    func add(_ found: [MacroItem]) -> (added: Int, skipped: Int) {
        var added = 0, skipped = 0
        for m in found {
            if isKnown(m) { skipped += 1; continue }
            var n = m; n.include = false
            items.append(n); added += 1
        }
        return (added, skipped)
    }

    /// `$MacroDef` records for the given macros, ready to drop into an Eos ASCII file.
    static func records(_ macros: [MacroItem]) -> [String] {
        var out: [String] = []
        for m in macros {
            out.append("$MacroDef \(m.number)")
            out.append("   Text \(m.name)")
            if let mode = m.mode, !mode.isEmpty { out.append("   $$MacroMode \(mode)") }
            if let c = m.color { out.append("   $$Data Color \(c)") }
            if !m.contents.isEmpty {
                out.append(" ")
                for l in m.contents { out.append("   $$MacroContents \(l)") }
                if !m.commands.isEmpty { out.append(" "); for l in m.commands { out.append("   $$MacroCommands \(l)") } }
            }
            out.append(" ")
        }
        return out
    }

    static let header = ["Ident 3:0", "Manufacturer ETC", "Console Eos", "$$Format 3.20", "$$Title Genius Palette Pro macros", " "]
}

extension AppModel {
    func exportMacros(_ lib: MacroLibrary) {
        let list = lib.ticked
        guard !list.isEmpty else { setStatus("Tick the macros to export first.", error: true); return }
        save((MacroLibrary.header + MacroLibrary.records(list)).joined(separator: "\n"), name: "\(baseName)_Macros.asc", type: UTType(filenameExtension: "asc") ?? .plainText, imports: ["Macros"])
    }
}

struct MacrosView: View {
    @EnvironmentObject var lib: MacroLibrary
    @EnvironmentObject var m: AppModel
    @State private var search = ""
    @State private var selection: UUID?
    @State private var importing = false
    @Environment(\.undoManager) private var undo
    @State private var fromArchive = false
    @State private var incoming: [MacroItem] = []
    @State private var chosen: Set<UUID> = []
    @State private var reviewing = false

    private var shown: [MacroItem] {
        search.isEmpty ? lib.items : lib.items.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.contents.joined(separator: " ").localizedCaseInsensitiveContains(search) }
    }

    @State private var page = 0
    @State private var asTable = false
    private let cols = 20

    private func matches(_ i: MacroItem) -> Bool {
        search.isEmpty || i.name.localizedCaseInsensitiveContains(search) || i.contents.joined(separator: " ").localizedCaseInsensitiveContains(search)
    }

    private func slot(_ n: Int) -> some View {
        let item = lib.items.first { $0.number == n }
        return Group {
            if let item { tile(item, n) } else { emptySlot(n) }
        }
        .frame(height: 54)
        .onDrop(of: [.text], isTargeted: nil) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let str = obj as? String, let from = UUID(uuidString: str) else { return }
                DispatchQueue.main.async {
                    guard let f = lib.items.firstIndex(where: { $0.id == from }) else { return }
                    let old = lib.items[f].number
                    if let o = lib.items.firstIndex(where: { $0.number == n && $0.id != from }) { lib.items[o].number = old }
                    lib.items[f].number = n
                }
            }
            return true
        }
    }

    private func emptySlot(_ n: Int) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.raised)
            Text("\(n)").font(.system(size: Theme.fMicro)).foregroundStyle(Theme.inkFaint).padding(3)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let it = MacroItem(number: n, name: "New Macro", contents: ["<Enter>"])
            lib.items.append(it); selection = it.id
        }
    }

    private func tile(_ item: MacroItem, _ n: Int) -> some View {
        let on = item.include, sel = selection == item.id
        let clash = clashes.contains(n) && on
        return ZStack {
            RoundedRectangle(cornerRadius: Theme.cr).fill(sel ? Theme.tone(0.42, 0.34, 0.30) : Theme.tone(0.30, 0.25, 0.23))
            Text(item.name).font(.system(size: Theme.fCaption)).multilineTextAlignment(.center).lineLimit(3)
                .padding(.horizontal, 3).padding(.bottom, 8)
            VStack {
                HStack {
                    Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: Theme.fSmall))
                        .foregroundStyle(on ? Theme.accent : Theme.inkDim)
                        .onTapGesture { bind(item.id, \.include).wrappedValue.toggle() }
                    Spacer()
                }
                Spacer()
                HStack(alignment: .bottom) {
                    Spacer()
                    Text("\(n)").font(.system(size: Theme.fMicro, weight: .semibold)).foregroundStyle(clash ? .red : Theme.inkDim)
                }
            }.padding(3)
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(on ? Theme.accent : (sel ? Theme.wash(0.6) : Color.clear), lineWidth: 1.5))
        .opacity(matches(item) ? 1 : 0.3)
        .contentShape(Rectangle())
        .onTapGesture { selection = item.id }
        .onDrag { NSItemProvider(object: item.id.uuidString as NSString) }
    }

    private var pages: [Int] { Array(Set([0, 1] + lib.items.map { max(0, $0.number - 1) / 200 })).sorted() }

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 18)
                Text("Macro").frame(width: 70, alignment: .leading)
                Text("Label").frame(width: 240, alignment: .leading)
                Text("Mode").frame(width: 120, alignment: .leading)
                Text("Macro Contents")
                Spacer()
            }
            .font(.system(size: Theme.fSmall, weight: .semibold)).foregroundStyle(Theme.inkDim)
            .padding(.horizontal, 12).frame(height: 28).background(Theme.raised)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(lib.items.sorted { $0.number < $1.number }.filter(matches)) { item in
                        let sel = selection == item.id
                        HStack(spacing: 10) {
                            Image(systemName: item.include ? "checkmark.square.fill" : "square").frame(width: 18)
                                .foregroundStyle(item.include ? Theme.accent : Theme.inkDim)
                                .onTapGesture { bind(item.id, \.include).wrappedValue.toggle() }
                            TextField("", value: bind(item.id, \.number), format: .number.grouping(.never))
                                .textFieldStyle(.plain).font(.system(size: Theme.fBody, weight: .semibold).monospacedDigit())
                                .foregroundStyle(clashes.contains(item.number) && item.include ? .red : Theme.accent).frame(width: 70)
                            TextField("", text: bind(item.id, \.name)).textFieldStyle(.plain).font(.system(size: Theme.fBody)).frame(width: 240)
                            Text(item.isDivider ? "" : (item.mode ?? "Default")).font(.system(size: Theme.fBody)).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                            Text(item.contents.joined(separator: "  ♦  ")).font(.system(size: Theme.fBody, design: .monospaced)).foregroundStyle(Theme.inkDim).lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(sel ? Theme.wash(0.10) : Color.clear)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                        .contentShape(Rectangle())
                        .onTapGesture { selection = item.id }
                    }
                }
            }
        }
    }

    private var clashes: Set<Int> {
        var seen = Set<Int>(), dup = Set<Int>()
        for i in lib.ticked where !i.isDivider { if !seen.insert(i.number).inserted { dup.insert(i.number) } }
        return dup
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Macros", text: $search).textFieldStyle(.plain).frame(maxWidth: 220)
                Picker("", selection: $asTable) { Text("Grid").tag(false); Text("Table").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 120)
                if !asTable { Picker("", selection: $page) {
                    ForEach(pages, id: \.self) { Text("\($0 * 200 + 1)–\($0 * 200 + 200)").tag($0) }
                }.pickerStyle(.menu).labelsHidden().fixedSize() }
                Spacer()
                Button { fromArchive = true } label: { Label("Add From Archive", systemImage: "archivebox") }
            }.padding(10)
            Divider()
            if asTable { table } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: cols), spacing: 4) {
                        ForEach(0..<200, id: \.self) { i in slot(page * 200 + i + 1) }
                    }.padding(10)
                }
            }
            Divider()
            editor.frame(height: 230)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "asc") ?? .plainText, .plainText, .data]) { r in
            guard case .success(let url) = r else { return }
            let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            review(url)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in if let url { DispatchQueue.main.async { review(url) } } }
            return true
        }
        .sheet(isPresented: $reviewing) { reviewSheet }
        .sheet(isPresented: $fromArchive) { CopyToShowWizard(pickFrom: .macro) { _ in }.environmentObject(m) }
    }

    private func review(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let found = try lib.parseASC(url: url)
            guard !found.isEmpty else { m.setStatus("No macros in \(url.lastPathComponent)", error: true); return }
            incoming = found
            chosen = Set(found.filter { !lib.isKnown($0) }.map(\.id))
            reviewing = true
        } catch { m.setStatus("Couldn't read that file: \(error.localizedDescription) Check it is an Eos ASCII export.", error: true) }
    }

    private var reviewSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Import Macros").font(.headline)
            List {
                ForEach(incoming) { item in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(get: { chosen.contains(item.id) }, set: { if $0 { chosen.insert(item.id) } else { chosen.remove(item.id) } }))
                            .labelsHidden().checkbox()
                        if item.isDivider { Text(item.name).foregroundStyle(Theme.accent) }
                        else {
                            Text("\(item.number)").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                            Text(item.name).lineLimit(1)
                            Spacer()
                            if lib.isKnown(item) { Text("In Library").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }.frame(height: 320)
            HStack {
                Button("All") { chosen = Set(incoming.map(\.id)) }
                Button("None") { chosen = [] }
                Spacer()
                Button("Cancel") { reviewing = false }.keyboardShortcut(.cancelAction)
                Button("Import \(chosen.count)") {
                    let n = lib.add(incoming.filter { chosen.contains($0.id) })
                    m.setStatus("Added \(n.added) macros" + (n.skipped > 0 ? ", \(n.skipped) already in the library" : ""))
                    reviewing = false
                }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
        }.padding(16).frame(width: 520)
    }

    private func bind<T>(_ id: UUID, _ kp: WritableKeyPath<MacroItem, T>) -> Binding<T> {
        Binding(get: { (lib.items.first { $0.id == id } ?? MacroItem(number: 0, name: "", contents: []))[keyPath: kp] },
                set: { v in if let i = lib.items.firstIndex(where: { $0.id == id }) { lib.items[i][keyPath: kp] = v } })
    }

    private func add(divider: Bool) {
        let n = (lib.items.map(\.number).max() ?? 0) + 1
        let item = MacroItem(number: n, name: divider ? "--- New section ---" : "New macro", contents: divider ? [] : ["<Enter>"])
        lib.items.append(item); selection = item.id
    }

    @ViewBuilder private var editor: some View {
        if let id = selection, lib.items.contains(where: { $0.id == id }) {
            let contents = Binding<String>(
                get: { bind(id, \.contents).wrappedValue.joined(separator: "\n") },
                set: { v in
                    var b = bind(id, \.contents); let lines = v.components(separatedBy: "\n")
                    if lines != b.wrappedValue { b.wrappedValue = lines; bind(id, \.commands).wrappedValue = [] }   // edited, so Eos rebuilds its own codes
                })
            let isDiv = lib.items.first { $0.id == id }?.isDivider ?? false
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Macro").font(.caption.weight(.semibold))
                        TextField("", value: bind(id, \.number), format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 70)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Label").font(.caption.weight(.semibold))
                        TextField("", text: bind(id, \.name)).textFieldStyle(.roundedBorder).frame(width: 220)
                    }
                    if !isDiv {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mode").font(.caption.weight(.semibold))
                            Picker("", selection: Binding(get: { bind(id, \.mode).wrappedValue ?? "" }, set: { bind(id, \.mode).wrappedValue = $0.isEmpty ? nil : $0 })) {
                                Text("Eos Default").tag(""); Text("Foreground").tag("Foreground"); Text("Background").tag("Background")
                            }.labelsHidden().frame(width: 140)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Macro Contents").font(.caption.weight(.semibold))
                            TextEditor(text: contents).font(.system(size: Theme.fBody, design: .monospaced))
                                .scrollContentBackground(.hidden).padding(4).background(Theme.wash(0.07))
                                .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.accent.opacity(0.7)))
                                .frame(maxWidth: .infinity)
                        }
                    } else { Spacer() }
                    Button(role: .destructive) { undo?.remember("Delete Macro", on: lib, was: lib.items, now: { lib.items }, apply: { lib.items = $0 }); lib.items.removeAll { $0.id == id }; selection = nil } label: { Image(systemName: "trash").accessibilityLabel("Delete Macro") }.padding(.top, 18)
                }
            }.padding(12)
        } else {
            Color.clear
        }
    }
}
