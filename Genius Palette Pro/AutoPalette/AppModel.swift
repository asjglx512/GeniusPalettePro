import SwiftUI
import os
import UniformTypeIdentifiers
import Combine

/// One fixture type taking part in the current session.
struct LoadedFixture: Identifiable {
    let id: String                 // library id
    var item: LibraryItem
    var fixture: Fixture
    var modeName: String
    var leader: Int                // By Type leader channel on the console
    var matchMode: String? = nil   // gel match: nil = Brightest, else "hybrid" or "spectral"
    var calChoice: String? = nil   // nil = automatic, "gdtf" = GDTF data only, else a library record id
    var eosPersonality: Int? = nil // personality chosen by hand; nil = best match in the loaded show file
    var libChoice: String? = nil   // Eos library personality (DCID) chosen by hand, "gdtf" = build from the GDTF; nil = best match
    var alias: String? = nil       // name used on the console labels instead of the GDTF's
    var custom: LibPersonality? = nil   // personality edited in the wizard; wins over everything else
}

@MainActor
final class AppModel: ObservableObject {
    let library = Library()
    @Published var startOpen = true   // the start window is showing
    @Published var backupList: [URL] = []   // backups of the open show, newest first
    var backupTimer: Timer?
    @Published var loaded: [LoadedFixture] = [] {
        didSet {
            saveLeaders()
            // Leader channels don't change any palette, so editing one skips the rebuild.
            let same = oldValue.count == loaded.count && zip(oldValue, loaded).allSatisfy { a, b in
                a.id == b.id && a.modeName == b.modeName && a.calChoice == b.calChoice && a.eosPersonality == b.eosPersonality
                    && a.libChoice == b.libChoice && a.alias == b.alias && a.custom == nil && b.custom == nil
            }
            if !same { regenerate() }
            else if oldValue.count == loaded.count, zip(oldValue, loaded).contains(where: { $0.matchMode != $1.matchMode }) { regenerateGels() }
        }
    }
    @Published var images: [String: PlatformImage] = [:]     // gobo images keyed "fixtureIndex:MediaFileName"
    @Published var byType = true   // always on: palettes are recorded once per fixture type, on its leader channel
    @Published var step = 10.0 { didSet { regenerate() } }
    @Published var steps: [String: Double] = [:] { didSet { regenerate() } }   // per-parameter overrides of `step`
    @Published var boxRotate = 50.0 { didSet { regenerate() } }   // box size (% of blade travel) used for the shutter rotation palettes
    @Published var palettes: [Palette] = [] { didSet { selCache = nil } }
    @Published var eosShow: EosShow?
    @Published var calibration: Calibration? = CalibrationStore.load()
    @Published var calBusy = false
    @Published var busyText: String?   // shown as a progress pill while something big is running
    @Published var fixtureIndex: [LibEntry] = EosFixtureLibrary.loadIndex() { didSet { entryByID = Dictionary(fixtureIndex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); tokenIndex = nil } }
    private(set) var entryByID: [String: LibEntry] = [:]
    fileprivate var tokenIndex: (sets: [Set<String>], inverted: [String: [Int]])?
    @Published var manufacturers: [Int: String] = EosFixtureLibrary.loadManufacturers()
    weak var rig: RigCheckModel?
    var pendingTemplate: PaletteTemplate?   // applied when the new show is created
    weak var macros: MacroLibrary?
    var scopedProject: URL?
    var seenOptional: Set<String> = []     // optional palettes already offered, so only new ones start unticked
    /// Changes since the last Save, shown as * after the show's name. Held apart so flipping it redraws only the title, never the sidebar mid-drag.
    let saveState = SaveState()
    var unsaved: Bool { get { saveState.unsaved } set { if saveState.unsaved != newValue { saveState.unsaved = newValue } } }
    var autosaving = false, autosavePending = false
    var lastBackupHash: Int?
    var lastWriteHash: Int?             // what is on disk after the last write, so an unchanged show isn't written again
    var savedHash: Int?                // what the show looked like at the last Save (or when it was opened)
    var sessionReady = false          // set once the last session has been restored, so launch can't overwrite it
    /// How long the show waits after a change before saving itself: longer in Low Power Mode, to spare the battery.
    static var saveDelay: Double { ProcessInfo.processInfo.isLowPowerModeEnabled ? 10 : 3 }
    private var sessionSink: AnyCancellable?
    private var librarySink: AnyCancellable?
    init() {
        // The sidebar reads the library through this model, so a move or removal there has to redraw it.
        librarySink = library.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        entryByID = Dictionary(fixtureIndex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        sessionSink = objectWillChange.debounce(for: .seconds(Self.saveDelay), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.saveSession() }
    }
    var libCache: [String: LibPersonality] = [:]
    var candCache: [String: [LibEntry]] = [:]
    var eosCache: [String: EosPersonality] = [:]
    @Published var libraryName: String? = UserDefaults.standard.string(forKey: "libName")
    @Published var libraryDate: Date? = UserDefaults.standard.object(forKey: "libDate") as? Date
    @Published var eosShowFile = ""
    var eosShowText: String?
    @Published var projectURL: URL?
    @Published var showEosPicker = false
    @Published var channelSetup: [String] = []   // newly added fixture types waiting for their channel numbers
    @Published var showGDTFPicker = false
    let gdtfStore = GDTFStore()
    let share = GDTFShareClient()
    @Published var customName: String?   // the show's name as typed by the user; the file name is used when empty
    @Published var off: Set<String> = [] { didSet { selCache = nil } }
    @Published var collapsed: Set<String> = []

    enum Tab { case fixture, gels, presets, focus, intensity, colourref, beamref, rig, macros, archive, preview }
    @Published var tab: Tab = .fixture
    @Published var paletteType: PaletteType = .color   // which of Colour or Beam the main workspace shows
    @Published var gelSelection: Set<String> = [] { didSet { regenerateGels() } }
    @Published var gelPalettes: [Palette] = [] { didSet { selCache = nil } }
    @Published var gelStart = 1001 { didSet { selCache = nil } }
    @Published var gelNumbering = GelNumbering() { didSet { selCache = nil } }

    @Published var colorStart = 5001 { didSet { selCache = nil } }   // clear of gel numbers (Lee/Rosco/Gam use their own catalogue numbers)
    @Published var beamStart = 5001 { didSet { selCache = nil } }
    @Published var host = UserDefaults.standard.string(forKey: "host") ?? "" { didSet { UserDefaults.standard.set(host, forKey: "host") } }
    @Published var port = UserDefaults.standard.object(forKey: "port") as? Int ?? 8000 { didSet { UserDefaults.standard.set(port, forKey: "port") } }

    @Published var status = ""
    @Published var statusIsError = false
    @Published var exportReceipt: ExportReceipt?
    @Published var sending = false

    var hasFixtures: Bool { !loaded.isEmpty }
    var title: String { loaded.map { $0.item.displayName }.joined(separator: "  +  ") }
    var leaders: [Int] { loaded.map(\.leader) }
    var names: [String] { loaded.map { f in (f.alias?.isEmpty == false ? f.alias! : nil) ?? (f.item.name.isEmpty ? f.item.fileName : f.item.name) } }
    var selectedIDs: Set<String> { Set(loaded.map(\.id)) }
    /// What the export button says: the whole show, or just the fixture (or fixtures) picked in the sidebar.
    var exportTitle: String { loaded.count == library.items.count ? "Export Show" : (loaded.count == 1 ? "Export Fixture" : "Export Fixtures") }

    var groups: [(name: String, palettes: [Palette])] {
        var order: [String] = [], map: [String: [Palette]] = [:]
        for p in palettes {
            if map[p.group] == nil { order.append(p.group) }
            map[p.group, default: []].append(p)
        }
        return order.map { ($0, map[$0]!) }
    }

    /// Everything that will be exported: ticked fixture palettes, then ticked gels.
    private var selCache: [Palette]?
    var selected: [Palette] {
        if let c = selCache { return c }
        let r = computeSelected()
        selCache = r
        return r
    }
    private func computeSelected() -> [Palette] {
        (numberStable(palettes).filter { !off.contains($0.key) } + numberedGels).map { p in
            var q = p
            q.baseKey = p.key
            if let o = numberOverride[p.slot] { q.number = o }
            if let l = labelOverride[p.slot] { q.label = l }
            return q
        }
    }

    /// A palette keeps its number whichever fixtures are on screen: the Whole Show view hands out numbers in order, and any
    /// single-fixture view reuses them (so Box 10% is the same number for every fixture). Palettes not seen before go on the end.
    private var registry: [String: Int] = [:]
    private func numberStable(_ ps: [Palette]) -> [Palette] {
        let whole = loaded.count == library.items.count
        if whole { registry = [:] }
        var next: [PaletteType: Int] = [.color: 0, .beam: 0]
        for (k, v) in registry { if let t = PaletteType(rawValue: String(k.prefix { $0 != "|" })) { next[t] = max(next[t] ?? 0, v + 1) } }
        // Numbers the user has pinned by hand are never handed out automatically.
        let pinned = Set(ps.compactMap { p in numberOverride[p.slot].map { p.type.rawValue + "|" + $0 } })
        return ps.map { p in
            var q = p
            let base = p.type == .color ? colorStart : beamStart
            if registry[p.slot] == nil {
                var n = next[p.type] ?? 0
                while pinned.contains(p.type.rawValue + "|" + String(base + n)) { n += 1 }
                registry[p.slot] = n; next[p.type] = n + 1
            }
            q.number = String(base + registry[p.slot]!)
            return q
        }
    }

    /// Numbers the user has dragged palettes to in the Preview grid, keyed by `Palette.slot`.
    @Published var numberOverride: [String: String] = [:] { didSet { selCache = nil } }
    /// Names the user has typed over the generated ones (double-click a tile), keyed by `Palette.slot`.
    @Published var labelOverride: [String: String] = [:] { didSet { selCache = nil } }

    /// Gel palettes numbered by gel number (Lee 201 -> 201, Rosco -> 201.1, Gam -> 201.2),
    /// falling back to `gelStart` onwards for gels without a plain number. Sorted so 201, 201.1, 201.2 sit together.
    var numberedGels: [Palette] {
        var fallback = gelStart
        var out: [Palette] = gelPalettes.map { p in
            var q = p
            if let id = p.gelID, let gel = GelCatalog.all.first(where: { $0.id == id }), let n = gelNumbering.number(for: gel) {
                q.number = n
            } else {
                q.number = String(fallback); fallback += 1
            }
            return q
        }
        out.sort { GelNumbering.value($0.number) < GelNumbering.value($1.number) }
        return out
    }

    /// The palette number a gel gets under the current scheme (for display next to the gel).
    func gelNumber(_ gel: Gel) -> String? { gelNumbering.number(for: gel) }

    /// Numbers used by more than one exported palette of the same type: these would overwrite each other on the console.
    var collisions: Set<String> {
        var seen: [String: Int] = [:]
        for p in selected { seen[p.type.rawValue + p.number, default: 0] += 1 }
        return Set(seen.filter { $0.value > 1 }.keys)
    }

    /// The palettes behind each clash, grouped by type and number, in number order.
    var clashGroups: [(type: PaletteType, number: String, palettes: [Palette])] {
        var by: [String: [Palette]] = [:]
        for p in selected { by[p.type.rawValue + "|" + p.number, default: []].append(p) }
        return by.values.filter { $0.count > 1 }
            .map { (type: $0[0].type, number: $0[0].number, palettes: $0) }
            .sorted { ($0.type.rawValue, GelNumbering.value($0.number)) < ($1.type.rawValue, GelNumbering.value($1.number)) }
    }

    /// Keeps the first palette at each clashing number and moves the others to the next free whole number above it.
    func separateDuplicates() {
        var used = Set(selected.map { $0.type.rawValue + "|" + $0.number })
        var moved = 0
        for g in clashGroups {
            for p in g.palettes.dropFirst() {
                var n = Int(Double(p.number) ?? 0) + 1
                while used.contains(p.type.rawValue + "|" + String(n)) || existing(p.type, String(n)) != nil { n += 1 }
                used.insert(p.type.rawValue + "|" + String(n))
                numberOverride[p.slot] = String(n); moved += 1
            }
        }
        setStatus("Moved \(moved) palette\(moved == 1 ? "" : "s") to free numbers.")
    }

    /// True when at least one loaded fixture has a colour system the gel solver can use (CMY flags or RGB/RGBW-style emitters).
    var hasCMY: Bool { loaded.contains { ColourSystems.detect($0.fixture, mode: $0.modeName) != nil } }
    /// e.g. ["MAC Viper XIP (CMY)", "Aura PXL (RGBW)"]
    var cmyFixtureNames: [String] {
        loaded.enumerated().compactMap { i, f in ColourSystems.detect(f.fixture, mode: f.modeName).map { "\(names[i]) (\($0.label))" } }
    }

    private var gelCache: [String: [Palette]] = [:]

    /// Gel palettes are cached per fixture, so clicking between fixtures costs nothing after the first time.
    /// A miss is worked out in the background and swapped in when done.
    func regenerateGels() {
        let chosen = GelCatalog.all.filter { gelSelection.contains($0.id) }
        let sig = "\(chosen.count):\(chosen.reduce(0) { $0 &+ $1.id.hashValue })"
        let jobs: [GelJob] = loaded.indices.map { i in
            let f = loaded[i]
            return GelJob(fixture: f.fixture, mode: f.modeName, cal: calRecord(for: i), match: ColourMatch(rawValue: f.matchMode ?? "") ?? .brightest)
        }
        let keys = jobs.enumerated().map { i, j in "\(loaded[i].id)|\(j.mode)|\(j.cal?.id ?? "-")|\(calibration?.sourceName ?? "")|\(j.match.rawValue)|\(i)|\(sig)" }
        gelJob += 1
        let job = gelJob
        if chosen.isEmpty { gelPalettes = []; return }
        if keys.allSatisfy({ gelCache[$0] != nil }) { gelPalettes = PaletteGenerator.merge(keys.map { gelCache[$0]! }); return }
        let have = Dictionary(uniqueKeysWithValues: keys.compactMap { k in gelCache[k].map { (k, $0) } })
        Task.detached(priority: .userInitiated) {
            var made = have
            for (i, j) in jobs.enumerated() where made[keys[i]] == nil {
                made[keys[i]] = PaletteGenerator.gelPalettes(chosen, fixture: j.fixture, mode: j.mode, fixtureIndex: i, calibration: j.cal, match: j.match)
            }
            let merged = PaletteGenerator.merge(keys.map { made[$0]! })
            let done = made
            await MainActor.run {
                for k in keys { self.gelCache[k] = done[k] }
                if self.gelCache.count > 60 { self.gelCache = Dictionary(uniqueKeysWithValues: keys.map { ($0, done[$0]!) }) }
                if self.gelJob == job { self.gelPalettes = merged }
            }
        }
    }

    struct GelJob: Sendable { var fixture: Fixture; var mode: String; var cal: CalRecord?; var match: ColourMatch }
    private var gelJob = 0

    // MARK: loading

    /// Adds several GDTF files to the library at once and shows the last one.
    func load(urls: [URL]) {
        var last: LibraryItem?, failed: [String] = [], fresh: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let fx = try GDTF.load(data: data)
                last = try library.add(data: data, fileName: url.lastPathComponent, fixture: fx)
                if let l = last, !loaded.contains(where: { $0.id == l.id }) { fresh.append(l.id) }
            } catch { failed.append(url.lastPathComponent) }
        }
        if last != nil { show(library.items); offerChannels(fresh) }
        if !failed.isEmpty { setStatus("Couldn't read: " + failed.joined(separator: ", ") + ". Check they are GDTF files and not damaged.", error: true) }
        else if urls.count > 1 { setStatus("Added \(urls.count) fixtures") }
    }

    /// Asks for By Type and unit channels once the picker that added the fixtures has closed.
    func offerChannels(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            channelSetup = (channelSetup + ids).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        }
    }

    enum ImportTarget { case library, show, both }

    /// Imports GDTF files into the downloaded GDTF library, the show, or both.
    func importGDTF(urls: [URL], to target: ImportTarget) { withBusy(String(localized: "Importing GDTF…")) { self.importGDTFNow(urls: urls, to: target) } }

    private func importGDTFNow(urls: [URL], to target: ImportTarget) {
        var failed: [String] = [], n = 0, fresh: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let fx = try GDTF.load(data: data)
                if target != .show { try gdtfStore.addFile(data: data, fixture: fx) }
                if target != .library { let it = try library.add(data: data, fileName: url.lastPathComponent, fixture: fx); if !loaded.contains(where: { $0.id == it.id }) { fresh.append(it.id) } }
                n += 1
            } catch { failed.append(url.lastPathComponent) }
        }
        if target != .library && n > 0 { show(library.items); offerChannels(fresh) }
        if !failed.isEmpty { setStatus("Couldn't read: " + failed.joined(separator: ", ") + ". Check they are GDTF files and not damaged.", error: true) }
        else if n > 0 { setStatus(target == .library ? "Imported \(n) to the library" : "Added \(n) fixtures") }
    }

    /// Adds a file to the library and shows it on its own.
    func load(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let fx = try GDTF.load(data: data)
            let item = try library.add(data: data, fileName: url.lastPathComponent, fixture: fx)
            show([item])
        } catch { setStatus(error.localizedDescription, error: true) }
    }

    /// Shows one or several library fixtures together (palettes are combined across them).
    /// Parsed fixtures and wheel images by library id, so switching between fixtures doesn't re-read the files.
    /// The manufacturer to show and sort by: the real name for Eos library fixtures.
    func maker(for item: LibraryItem) -> String {
        if let eid = item.eosID, let e = entryByID[eid] { return manufacturers[e.mfr] ?? item.manufacturer }
        return item.manufacturer
    }
    var symbolCache: [String: SymbolKind] = [:]
    private var parsedCache: [String: (fixture: Fixture, images: [String: PlatformImage])] = [:]

    /// Adds a fixture from the downloaded GDTF library to the show.
    func addStored(_ s: StoredGDTF) {
        guard let data = gdtfStore.data(for: s) else { setStatus("\(s.title) is missing from the GDTF library.", error: true); return }
        do {
            let fx = try GDTF.load(data: data)
            let item = try library.add(data: data, fileName: "\(s.manufacturer)@\(s.fixture)@\(s.revision).gdtf", fixture: fx)
            let isNew = !loaded.contains(where: { $0.id == item.id })
            show(loaded.map(\.item) + (isNew ? [item] : []))
            if isNew { offerChannels([item.id]) }
        } catch { setStatus(error.localizedDescription, error: true) }
    }

    func show(_ items: [LibraryItem]) {
        let t0 = Date(); defer { Perf.log.notice("show(\(items.count)) \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        var out: [LoadedFixture] = []
        var imgs: [String: PlatformImage] = [:]
        for item in items {
            do {
                let fx: Fixture
                let existing = loaded.first(where: { $0.id == item.id })
                let idx = out.count
                if let c = parsedCache[item.id] {
                    fx = c.fixture
                    for (k, v) in c.images { imgs["\(idx):\(k)"] = v }
                } else if let eid = item.eosID {
                    guard let entry = entryByID[eid], let lp = EosFixtureLibrary.personality(entry) else {
                        throw EosFixtureLibrary.Failure(errorDescription: "\(item.name): the Eos fixture library isn't loaded. Load it in Settings, then add the fixture again.")
                    }
                    fx = PersonalityBuilder.toFixture(lp)
                    libCache[entry.id] = lp
                    var own: [String: PlatformImage] = [:]
                    for dc in Set(fx.wheels.values.flatMap { $0.compactMap(\.media) } + fx.modes.flatMap { $0.extras.compactMap(\.media) }) {
                        if let d = EosWheelLibrary.picture(String(dc.dropFirst(4))), let img = Imaging.image(from: d, maxSide: 64) { imgs["\(idx):\(dc)"] = img; own[dc] = img }
                    }
                    parsedCache[item.id] = (fx, own)
                } else {
                    let data = try library.data(for: item)
                    fx = try GDTF.load(data: data)
                    let media = Set(fx.wheels.values.flatMap { $0.compactMap(\.media) })
                    var own: [String: PlatformImage] = [:]
                    for (k, v) in GDTF.wheelImages(data: data, names: Array(media)) {
                        if let img = Imaging.image(from: v, maxSide: 64) { imgs["\(idx):\(k)"] = img; own[k] = img }
                    }
                    parsedCache[item.id] = (fx, own)
                }
                out.append(LoadedFixture(id: item.id, item: item, fixture: fx,
                                         modeName: existing?.modeName ?? UserDefaults.standard.string(forKey: "mode." + item.id).flatMap { m in fx.modes.contains(where: { $0.name == m }) ? m : nil } ?? (fx.modes.first(where: { $0.name == "Extended" }) ?? fx.modes.first)?.name ?? "",
                                         leader: existing?.leader ?? savedLeader(item.id) ?? 8001 + out.count,
                                         libChoice: existing?.libChoice ?? item.eosID,
                                         alias: existing?.alias ?? UserDefaults.standard.string(forKey: "alias." + item.id)))   // by-type channels conventionally live in the 80xx range
            } catch { setStatus(error.localizedDescription, error: true) }
        }
        images = imgs
        // Clicking the fixture that is already showing must not touch the ticks: nothing regenerates, so clearing them would tick every optional palette.
        if out.map(\.id) != loaded.map(\.id) { off.removeAll(); seenOptional.removeAll() }
        Self.separateLeaders(&out)
        loaded = out
        if !out.isEmpty { setStatus("") }
    }

    func closeAll() { loaded = []; images = [:]; setStatus("") }

    func remove(_ item: LibraryItem) {
        if loaded.contains(where: { $0.id == item.id }) { show(loaded.map(\.item).filter { $0.id != item.id }) }
        parsedCache[item.id] = nil
        library.remove(item)
    }

    /// Names of the rotation and index sweeps in the loaded fixtures, each of which can have its own step.
    var sweepNames: [String] {
        var seen = Set<String>(), out: [String] = []
        for f in loaded {
            guard let mode = f.fixture.modes.first(where: { $0.name == f.modeName }) ?? f.fixture.modes.first else { continue }
            for rf in mode.rangeFunctions where rf.attribute.hasPrefix("Spin") && seen.insert(rf.name).inserted { out.append(rf.name) }
        }
        for k in palettes.compactMap(\.sweepKey) where seen.insert(k).inserted { out.append(k) }
        for (k, v) in steps where v <= 0 && !SettingsView.stepKeys.contains(k) && seen.insert(k).inserted { out.append(k) }
        return out.sorted()
    }

    func regenerate() {
        let per = loaded.enumerated().map { i, f in
            PaletteGenerator.generate(f.fixture, mode: f.modeName, step: step, steps: steps, boxRotate: boxRotate, fixtureIndex: i)
        }
        palettes = PaletteGenerator.merge(per, names: names)
        markNewOptionals()
        regenerateGels()
    }

    /// Optional palettes (the library's extras) start unticked the first time they appear.
    func markNewOptionals() {
        for p in palettes where p.optional && !seenOptional.contains(p.key) { seenOptional.insert(p.key); off.insert(p.key) }
    }

    // MARK: Eos colour calibration

    private func emitterParams(_ f: LoadedFixture) -> Set<String> {
        if case .emitters(let em)? = ColourSystems.detect(f.fixture, mode: f.modeName) { return Set(em.map(\.param)) }
        return []
    }
    private func colourKind(_ f: LoadedFixture) -> CalRecord.Kind? {
        switch ColourSystems.detect(f.fixture, mode: f.modeName) { case .cmy?: return .cmy; case .emitters?: return .emitters; case nil: return nil }
    }

    /// The Eos calibration record used for a fixture, or nil to use the GDTF's own colour data.
    func calRecord(for i: Int) -> CalRecord? {
        guard let cal = calibration, i < loaded.count else { return nil }
        let f = loaded[i]
        if f.calChoice == "gdtf" { return nil }
        if let id = f.calChoice { return cal.record(id) }
        if let off = libEntry(for: i).flatMap({ EosFixtureLibrary.personality($0)?.spectrumOffset }), let r = cal.records.first(where: { $0.offset == off }) { return r }   // the personality's own colour data
        return CalibrationMatch.auto(cal, fixture: f.fixture, mode: f.modeName, dcid: personality(for: i)?.dcid, emitterParams: emitterParams(f))
    }

    /// Hybrid and Spectral need an Eos calibration with spectra for a fixture with more than three emitters.
    func canMatchSpectrally(_ i: Int) -> Bool {
        guard i < loaded.count, let rec = calRecord(for: i), case .emitters(let em)? = ColourSystems.detect(loaded[i].fixture, mode: loaded[i].modeName) else { return false }
        return em.count > 3 && em.allSatisfy { rec.spectra[$0.param]?.count == 41 }
    }

    private var calCandCache: [String: [CalRecord]] = [:]
    func calCandidates(for i: Int) -> [CalRecord] {
        guard let cal = calibration, i < loaded.count, let k = colourKind(loaded[i]) else { return [] }
        let params = emitterParams(loaded[i])
        let key = "\(k)|\(params.sorted().joined(separator: ","))|\(cal.records.count)|\(libraryDate?.timeIntervalSince1970 ?? 0)"
        if let hit = calCandCache[key] { return hit }
        let r = CalibrationMatch.candidates(cal, kind: k, emitterParams: params)
        calCandCache[key] = r
        return r
    }

    func importCalibration(url: URL) {
        calBusy = true; setStatus("Reading Eos Library…")
        Task {
            do {
                let cal = try await Task.detached(priority: .userInitiated) { try CalibrationImport.run(zipURL: url) }.value
                CalibrationStore.save(cal)
                calibration = cal
                regenerateGels()
                let count = try await Task.detached(priority: .userInitiated) { try EosFixtureLibrary.importZip(url) }.value
                fixtureIndex = EosFixtureLibrary.loadIndex()
                manufacturers = EosFixtureLibrary.loadManufacturers()
                libCache = [:]; candCache = [:]; eosCache = [:]; parsedCache = [:]
                if !loaded.isEmpty { show(loaded.map(\.item)) }
                libraryName = url.lastPathComponent; libraryDate = Date()
                UserDefaults.standard.set(libraryName, forKey: "libName"); UserDefaults.standard.set(libraryDate, forKey: "libDate")
                setStatus("Read \(count), \(cal.records.count) calibration records")
            } catch { setStatus(error.localizedDescription, error: true) }
            calBusy = false
        }
    }

    func clearCalibration() { libraryName = nil; libraryDate = nil; UserDefaults.standard.removeObject(forKey: "libName"); UserDefaults.standard.removeObject(forKey: "libDate"); CalibrationStore.clear(); EosFixtureLibrary.clear(); fixtureIndex = []; manufacturers = [:]; libCache = [:]; candCache = [:]; eosCache = [:]; calibration = nil; regenerateGels() }

    // MARK: Eos show file (compatibility)

    /// Shows the progress pill, lets it draw, then runs work that would otherwise freeze the window without explanation.
    func withBusy(_ text: String, _ work: @escaping () -> Void) {
        busyText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            work()
            self?.busyText = nil
        }
    }

    func loadShow(url: URL) { withBusy(String(localized: "Reading Eos ASCII…")) { self.loadShowNow(url: url) } }

    private func loadShowNow(url: URL) {
        if ["esf3d", "esf2", "esf"].contains(url.pathExtension.lowercased()) {
            setStatus("This is a native Eos show file, which can't be read. In Eos choose File, Export, ASCII and pick the .asc file instead.", error: true); return
        }
        do {
            let show = try EosASCII.load(url: url)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url) { eosShowText = String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self) }
            EosShowNames.table = show.paramNames
            eosShow = show; eosShowFile = url.lastPathComponent
            setStatus("Read \(show.personalities.count) personalities")
            objectWillChange.send()
        } catch { setStatus(error.localizedDescription, error: true) }
    }

    func clearShow() { eosShow = nil; eosShowText = nil; eosShowFile = ""; EosShowNames.table = [:]; objectWillChange.send() }

    func personality(for i: Int) -> EosPersonality? {
        guard i < loaded.count else { return nil }
        guard let show = eosShow else { return libraryEos(for: i) }
        let f = loaded[i]
        if let id = f.eosPersonality { return show.personality(id) }
        return EosCompat.guess(fixture: f.fixture, mode: f.modeName, in: show)
    }

    func report(for i: Int) -> CompatReport? {
        guard let p = personality(for: i) else { return nil }
        return EosCompat.check(fixture: loaded[i].fixture, mode: loaded[i].modeName, against: p)
    }

    /// Fixtures where a loaded show file exists but no personality matched, or one matched with real problems.
    var compatProblems: Int {
        guard eosShow != nil else { return 0 }
        return loaded.indices.filter { report(for: $0).map { !$0.safe } ?? true }.count
    }

    /// The value Eos receives for a parameter, in the console's own units.
    func consoleValue(_ v: ParamValue) -> Double { EosCompat.consoleValue(v, personality: personality(for: v.fixture)) }

    // MARK: leader channels (remembered per fixture)

    private func savedLeader(_ id: String) -> Int? {
        let v = UserDefaults.standard.integer(forKey: "leader." + id)
        return v > 0 ? v : nil
    }
    private func saveLeaders() {
        loaded.forEach {
            UserDefaults.standard.set($0.leader, forKey: "leader." + $0.id)
            UserDefaults.standard.set($0.modeName, forKey: "mode." + $0.id)
            UserDefaults.standard.set($0.alias ?? "", forKey: "alias." + $0.id)
        }
    }

    /// Remembered or saved leader channels can collide with each other or with the 80xx default: later types move to the next free number.
    static func separateLeaders(_ l: inout [LoadedFixture]) {
        var used = Set<Int>()
        for i in l.indices where !used.insert(l[i].leader).inserted {
            var n = 8001
            while used.contains(n) { n += 1 }
            l[i].leader = n; used.insert(n)
        }
    }

    /// Gives every loaded fixture type its own leader channel, counting up from `start`.
    func numberByTypeChannels(from start: Int, step: Int = 1) {
        for i in loaded.indices { loaded[i].leader = start + i * step }
    }

    /// Loads a library fixture alongside the ones already shown (if it isn't already).
    func ensureLoaded(_ item: LibraryItem) {
        if !loaded.contains(where: { $0.id == item.id }) { show(loaded.map(\.item) + [item]) }
    }

    // MARK: selection

    func isOn(_ p: Palette) -> Bool { !off.contains(p.key) }
    func set(_ p: Palette, _ on: Bool) { if on { off.remove(p.key) } else { off.insert(p.key) } }
    func setGroup(_ ps: [Palette], _ on: Bool) { ps.forEach { set($0, on) } }
    func setAll(_ on: Bool) { setGroup(palettes, on) }

    /// Tooltip text: what a palette sets, per fixture.
    func detail(_ p: Palette) -> String {
        if loaded.count > 1 {   // with several fixture types, just say which ones the palette is set on
            var seen = Set<Int>(), order: [String] = []
            for v in p.values where v.fixture < names.count && seen.insert(v.fixture).inserted { order.append(names[v.fixture]) }
            return order.joined(separator: "\n") + (p.note.map { "\n" + $0 } ?? "")
        }
        return p.values.map { v in
            let n = loaded.count > 1 && v.fixture < names.count ? names[v.fixture] + ": " : ""
            return "\(n)\(v.param) \(g(consoleValue(v)))\(v.dmx != nil && v.attribute == "Zoom" ? (personality(for: v.fixture) == nil ? "° (GDTF)" : "° (Eos)") : "")"
        }.joined(separator: "\n") + (p.note.map { "\n" + $0 } ?? "")
    }

    // MARK: export

    var baseName: String {
        (customName.flatMap { $0.isEmpty ? nil : $0 } ?? projectURL?.deletingPathExtension().lastPathComponent ?? (loaded.count == 1 ? title : "Combined")).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "_")
    }

    /// Types taking part in an ASCII export, with their personalities, leader channels and patched channels.
    var ascTypes: [EosASCIIExport.TypeInfo] {
        guard let show = eosShow else { return [] }
        return EosASCIIExport.types(loaded: loaded, names: names, personalities: loaded.indices.map { personality(for: $0) }, show: show)
    }

    /// Why the ASCII export can't be trusted yet (empty when it can).
    var ascProblems: [String] { ascProblems(byType: byType) }
    func ascProblems(byType: Bool) -> [String] {
        guard let show = eosShow else { return ["Existing-show exports need your Eos show file. Load it in Settings, Eos Show File."] }
        var p = EosASCIIExport.check(ascTypes, show: show, byType: byType).errors
        for i in loaded.indices { if let r = report(for: i), !r.safe { p.append("\(names[i]): GDTF and Eos personality differ") } }
        return p
    }

    func exportASCII(byType: Bool = true, choice: ExportChoice = ExportChoice()) {
        let problems = ascProblems(byType: byType)
        guard let show = eosShow, problems.isEmpty else { setStatus(problems.first ?? "Can't export.", error: true); return }
        let r = EosASCIIExport.asc(selected.filter(choice.keeps), types: ascTypes, show: show, byType: byType)
        save(r.text, name: "\(baseName)_Palettes.asc", type: UTType(filenameExtension: "asc") ?? .plainText, imports: Self.importBoxes(selected.filter(choice.keeps)))
        if !r.warnings.isEmpty { setStatus("Saved with \(r.warnings.count) notes: " + r.warnings.prefix(2).joined(separator: " "), error: true) }
    }

    func exportCSV(choice: ExportChoice = ExportChoice()) { save(EosExport.csv(selected.filter(choice.keeps), fixtureNames: names, value: consoleValue), name: "\(baseName)_Palettes_Summary.csv", type: .commaSeparatedText) }
    func exportCommands(byType: Bool = true, choice: ExportChoice = ExportChoice()) { save(EosExport.commandScript(selected.filter(choice.keeps), channels: leaders, byType: byType, value: consoleValue), name: "\(baseName)_Console_Commands.txt", type: .plainText) }

    /// The boxes to tick in Eos's import window for palettes of these kinds.
    static func importBoxes(_ palettes: [Palette]) -> [String] {
        var out: [String] = []
        if palettes.contains(where: { $0.type == .color }) { out.append("Color Palette") }
        if palettes.contains(where: { $0.type == .beam }) { out.append("Beam Palette") }
        return out
    }

    /// What to do in Eos so importing adds to the show instead of replacing it. `boxes` are the Eos import-window boxes this file needs.
    static func importAdvice(_ boxes: [String]) -> String {
        "In Eos: File, Import, USITT ASCII, As Library Fixtures. In the import window turn Merge Data? on and tick only " + (boxes.isEmpty ? "what the file holds" : boxes.joined(separator: ", ")) + "."
    }

    func save(_ text: String, name: String, type: UTType, imports: [String] = []) {
        guard LicenseManager.shared.isLicensed || !LicenseManager.enabled else { needLicence(); return }
        Dialog.save(name: name, types: [type]) { [self] url in
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                setStatus("Saved \(url.lastPathComponent)")
                exportReceipt = ExportReceipt(url: url, counts: ExportReceipt.count(text), boxes: imports, isASCII: url.pathExtension.lowercased() == "asc")
            } catch { setStatus(error.localizedDescription, error: true) }
        }
    }

    func needLicence() {
        setStatus("License needed to export. Choose Genius Palette Pro ▸ Enter License", error: true)
        NotificationCenter.default.post(name: .needLicence, object: nil)
    }

    func sendOSC() {
        guard LicenseManager.shared.isLicensed || !LicenseManager.enabled else { needLicence(); return }
        let ps = selected
        let cmds = EosExport.commands(ps, channels: leaders, byType: byType, value: consoleValue)
        let (h, p) = (host.trimmingCharacters(in: .whitespaces), port)
        sending = true; setStatus("Sending…")
        Task {
            do {
                try await OSC.send(cmds, host: h, port: p)
                setStatus("Sent \(cmds.count) commands to \(h)")
            } catch { setStatus(error.localizedDescription, error: true) }
            sending = false
        }
    }

    func setStatus(_ s: String, error: Bool = false) { status = s; statusIsError = error }
}

// MARK: - Eos library personalities (new-show export)

extension AppModel {
    private static let noise: Set<String> = ["led", "fixture", "professional", "martin", "etc", "the"]
    private static func tokens(_ s: String) -> Set<String> {
        var parts: [String] = [], cur = ""
        for u in s.lowercased().unicodeScalars {
            if (u >= "a" && u <= "z") || (u >= "0" && u <= "9") { cur.unicodeScalars.append(u) }
            else if !cur.isEmpty { parts.append(cur); cur = "" }
        }
        if !cur.isEmpty { parts.append(cur) }
        var out = Set<String>(), k = 0
        while k < parts.count {
            var t = parts[k]
            if t == "series", k + 1 < parts.count, let f = parts[k + 1].first, f.isNumber { t = "s" + parts[k + 1]; k += 1 }
            k += 1
            if noise.contains(t) { continue }
            if t.hasSuffix("deg"), t.count > 3, t.dropLast(3).allSatisfy(\.isNumber) { continue }
            out.insert(t)
        }
        return out
    }

    /// Every library entry's name tokens, and which entries share each token: built once so matching a fixture doesn't read all 88,000 names.
    private func libraryTokens() -> (sets: [Set<String>], inverted: [String: [Int]]) {
        if let t = tokenIndex { return t }
        var sets: [Set<String>] = [], inv: [String: [Int]] = [:]
        sets.reserveCapacity(fixtureIndex.count)
        for (i, e) in fixtureIndex.enumerated() {
            let t = Self.tokens(e.model + " " + e.mode)
            sets.append(t)
            for w in t { inv[w, default: []].append(i) }
        }
        tokenIndex = (sets, inv)
        return (sets, inv)
    }

    /// Library personalities that look like this GDTF fixture and mode, best first.
    func libCandidates(for i: Int) -> [LibEntry] {
        guard i < loaded.count, !fixtureIndex.isEmpty else { return [] }
        let f = loaded[i]
        let key = names[i] + "|" + f.modeName
        if let hit = candCache[key] { return hit }
        let t0 = Date(); let result = computeCandidates(i); Perf.log.notice("candidates \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        candCache[key] = result
        return result
    }

    private func computeCandidates(_ i: Int) -> [LibEntry] {
        let f = loaded[i]
        let want = Self.tokens(names[i] + " " + f.modeName)
        let idx = libraryTokens()
        var seen = Set<Int>()
        for w in want { for j in idx.inverted[w] ?? [] { seen.insert(j) } }
        var scored: [(LibEntry, Double)] = []
        for j in seen {
            let have = idx.sets[j]
            let inter = Double(want.intersection(have).count), uni = Double(want.union(have).count)
            let sc = uni == 0 ? 0 : inter / uni
            if sc >= 0.5 { scored.append((fixtureIndex[j], sc)) }
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.id < $1.0.id }.prefix(40).map(\.0)
    }

    /// The chosen library personality, or the best match when nothing was chosen by hand.
    func libEntry(for i: Int) -> LibEntry? {
        guard i < loaded.count else { return nil }
        if let c = loaded[i].custom { return c.entry }
        if loaded[i].libChoice == "gdtf" { return gdtfPersonality(for: i)?.entry }
        if let id = loaded[i].libChoice, let e = entryByID[id] { return e }
        return libCandidates(for: i).first
    }

    func gdtfPersonality(for i: Int) -> LibPersonality? {
        guard i < loaded.count else { return nil }
        let key = "gdtf|\(i)|\(names[i])|\(loaded[i].modeName)"
        if let hit = libCache[key] { return hit }
        let p = PersonalityBuilder.fromGDTF(loaded[i].fixture, mode: loaded[i].modeName, name: names[i])
        if let p { libCache[key] = p }
        return p
    }

    func libPersonality(for i: Int) -> LibPersonality? {
        guard i < loaded.count else { return nil }
        if let c = loaded[i].custom { return c }
        if loaded[i].libChoice == "gdtf" { return gdtfPersonality(for: i) }
        guard let e = libEntry(for: i) ?? (libCandidates(for: i).isEmpty ? gdtfEntry(i) : nil) else { return nil }
        if e.pos < 0 { return gdtfPersonality(for: i) }
        if let p = libCache[e.id] { return p }
        guard let p = EosFixtureLibrary.personality(e) else { return nil }
        libCache[e.id] = p
        return p
    }

    /// The library personality in the same form as one read from a show file, so the existing export and checks work unchanged.
    /// When the library has nothing close, fall back to a personality built from the GDTF.
    private func gdtfEntry(_ i: Int) -> LibEntry? { gdtfPersonality(for: i)?.entry }

    func libraryEos(for i: Int) -> EosPersonality? {
        guard let p = libPersonality(for: i) else { return nil }
        let key = "\(i)|" + p.entry.id
        if let hit = eosCache[key] { return hit }
        let text = EosFixtureLibrary.block(p, id: 66000 + i).joined(separator: "\n")
        let r = EosASCII.parse(text).personalities.first
        if let r { eosCache[key] = r }
        return r
    }

    var newShowProblems: [String] {
        if fixtureIndex.isEmpty && loaded.contains(where: { $0.custom == nil && $0.libChoice != "gdtf" }) { return ["Load the Eos library first"] }
        var out: [String] = []
        for i in loaded.indices where libPersonality(for: i) == nil { out.append("\(names[i]): no Eos personality") }
        let l = leaders
        if Set(l).count != l.count { out.append("Two fixture types share a leader channel") }
        return out
    }

    /// Stable personality id for a library fixture, so a second export never reuses (and overwrites) another fixture's id.
    private func newShowPersID(_ key: String, taken: inout Set<Int>) -> Int {
        var h: UInt32 = 5381
        for u in key.utf8 { h = h &* 33 &+ UInt32(u) }
        var id = 60000 + Int(h % 4000) * 2
        while taken.contains(id) { id += 2 }
        taken.insert(id)
        return id
    }

    /// What the Export show sheet has ticked. `skipGroups` holds palette group names left out.
    struct ExportChoice {
        var personalities = true
        var gels = true
        var macros = true
        var skipGroups: Set<String> = []
        func keeps(_ p: Palette) -> Bool { p.gelID != nil ? gels : !skipGroups.contains(p.group) }
    }

    /// The cards on one reference page as empty records, so they exist on the console and are updated there with what they need.
    func exportReferences(_ cat: String, rig: RigCheckModel) {
        let record: String, title: String, file: String
        switch cat {
        case "preset": (record, title, file) = ("Preset", "presets", "Presets")
        case "focus": (record, title, file) = ("FocusPalette", "focus palettes", "Focus_Palettes")
        case "intensity": (record, title, file) = ("IntensPalette", "intensity palettes", "Intensity_Palettes")
        case "colour": (record, title, file) = ("ColorPalette", "color palettes", "Color_Palettes")
        default: (record, title, file) = ("BeamPalette", "beam palettes", "Beam_Palettes")
        }
        let cards = rig.presets.filter { $0.cat == cat }.sorted { $0.number < $1.number }
        guard !cards.isEmpty else { setStatus("There are no \(title) to export.", error: true); return }
        var out = ["Ident 3:0", "Manufacturer ETC", "Console Eos", "$$Format 3.20", "$$Title Genius Palette Pro \(title)", " "]
        for c in cards { out += ["$\(record) \(c.number)", "   Text \(c.label)", " "] }
        save(out.joined(separator: "\n") + "\n", name: "\(baseName)_\(file).asc", type: UTType(filenameExtension: "asc") ?? .plainText, imports: [{ switch cat { case "preset": return "Presets"; case "focus": return "Focus Palette"; case "intensity": return "Intensity Palette"; case "colour": return "Color Palette"; default: return "Beam Palette" } }()])
    }

    /// Just the Rig Check cue lists, for importing into a show that already has the fixtures and palettes.
    func exportRigCheck(_ rig: RigCheckModel) {
        guard let out = rig.export(self) else {
            setStatus("There are no Rig Check cues to export. Enter channels for a fixture type that has cues.", error: true); return
        }
        save(out.text, name: "\(baseName)_Rig_Check.asc", type: UTType(filenameExtension: "asc") ?? .plainText, imports: ["Cues"])
        if !out.warnings.isEmpty { setStatus("Saved with \(out.warnings.count) notes: " + out.warnings.prefix(2).joined(separator: " "), error: true) }
    }

    func exportNewShow(rig: RigCheckModel? = nil, macros: [MacroItem] = [], choice: ExportChoice = ExportChoice()) {
        guard newShowProblems.isEmpty else { setStatus(newShowProblems[0], error: true); return }
        var takenPers = Set<Int>()
        var blocks: [String] = [], patches: [String] = []
        var ids: [Int] = []
        for i in loaded.indices {
            guard let p = libPersonality(for: i) else { continue }
            let id = newShowPersID(p.entry.id, taken: &takenPers)
            ids.append(id)
            blocks += EosFixtureLibrary.block(p, id: id)
            patches += ["$Patch \(loaded[i].leader) \(id) 0 0 1", "   $$Pers \(p.entry.name)", "   Text By Type Channel - \(names[i])", " "]
        }
        let synthetic = EosASCII.parse((blocks + patches).joined(separator: "\n"))
        let pers = ids.compactMap { synthetic.personality($0) }
        guard pers.count == loaded.count else { setStatus("Couldn't build the Eos personalities. Check the Eos fixture library is loaded in Settings.", error: true); return }
        let types = EosASCIIExport.types(loaded: loaded, names: names, personalities: pers.map { Optional($0) }, show: synthetic)
        // No "Clear All": importing adds to the show instead of wiping what is already there.
        let rigPatches = rig?.patchLines(self, persIDs: ids) ?? []
        let r = EosASCIIExport.asc(selected.filter(choice.keeps), types: types, show: synthetic, byType: byType,
                                   preamble: (choice.personalities ? blocks + patches : []) + rigPatches)
        var text = r.text
        var rigNotes: [String] = []
        var withCues = false
        if let rig, let cues = rig.export(self, header: false) { text += "\n" + cues.text; rigNotes = cues.warnings; withCues = true }
        if !macros.isEmpty { text += "\n" + MacroLibrary.records(macros).joined(separator: "\n") + "\n" }
        save(text, name: "\(baseName)_\((["Fixtures"].filter { _ in choice.personalities } + ["Palettes"] + (rig == nil ? [] : ["Rig_Check"]) + (macros.isEmpty ? [] : ["Macros"])).joined(separator: "_")).asc", type: UTType(filenameExtension: "asc") ?? .plainText, imports: (choice.personalities ? ["Fixtures", "Patch"] : (rigPatches.isEmpty ? [] : ["Patch"])) + Self.importBoxes(selected.filter(choice.keeps)) + (withCues ? ["Cues"] : []) + (macros.isEmpty ? [] : ["Macros"]))
        var notes = r.warnings + rigNotes
        for i in loaded.indices { if let rep = EosCompat.check(fixture: loaded[i].fixture, mode: loaded[i].modeName, against: pers[i]) as CompatReport?, !rep.safe { notes.append("\(names[i]): GDTF and Eos personality differ") } }
        if !notes.isEmpty { setStatus("Saved with \(notes.count) notes: " + notes.prefix(2).joined(separator: " "), error: true) }
    }
}


// MARK: - keeping clear of palettes already in the show

extension AppModel {
    /// Selected palettes whose number is already used by a different palette in the loaded show file.
    var showClashes: Set<String> {
        guard let show = eosShow, !show.palettes.isEmpty else { return [] }
        return Set(selected.map { $0.type.rawValue + "|" + $0.number }.filter { show.palettes[$0] != nil })
    }

    /// What the loaded show already holds at a palette number, if anything.
    func existing(_ type: PaletteType, _ number: String) -> String? { eosShow?.palettes[type.rawValue + "|" + number] }

    /// Moves every clashing palette to the next free whole number above its own, clear of the show and of each other.
    func moveClearOfShow() {
        guard let show = eosShow else { return }
        var used = Set(selected.map { $0.type.rawValue + "|" + $0.number })
        let bad = selected.filter { show.palettes[$0.type.rawValue + "|" + $0.number] != nil }
        for p in bad {
            var n = Int(Double(p.number) ?? 0) + 1
            while used.contains(p.type.rawValue + "|" + String(n)) || show.palettes[p.type.rawValue + "|" + String(n)] != nil { n += 1 }
            used.insert(p.type.rawValue + "|" + String(n))
            numberOverride[p.slot] = String(n)
        }
        setStatus("Moved \(bad.count) palette\(bad.count == 1 ? "" : "s") to free numbers.")
    }
}


final class SaveState: ObservableObject { @Published var unsaved = false }

enum Perf { static let log = Logger(subsystem: "gp.perf", category: "ui") }


/// What an export wrote, shown once it is saved.
struct ExportReceipt: Identifiable {
    let id = UUID()
    let url: URL
    let counts: [(label: String, n: Int)]
    let boxes: [String]
    let isASCII: Bool

    static func count(_ text: String) -> [(label: String, n: Int)] {
        let kinds: [(String, String)] = [("$Patch ", "Fixtures"), ("$ColorPalette ", "Color Palettes"), ("$BeamPalette ", "Beam Palettes"), ("$FocusPalette ", "Focus Palettes"),
                                         ("$IntensPalette ", "Intensity Palettes"), ("$Preset ", "Presets"), ("$Cue ", "Cues"), ("$Macro ", "Macros"), ("$Group ", "Groups")]
        var n: [String: Int] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            for (prefix, label) in kinds where line.hasPrefix(prefix) { n[label, default: 0] += 1 }
        }
        return kinds.compactMap { k in n[k.1].map { (k.1, $0) } }
    }
}
