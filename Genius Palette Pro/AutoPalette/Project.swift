import SwiftUI
import UniformTypeIdentifiers

/// Everything that makes up one show's palette set, saved as a single `.gpp` file.
/// The fixture GDTFs and the Eos show file are embedded so a project opens on any Mac.
struct ProjectFile: Codable {
    struct Fx: Codable {
        var id: String, fileName: String, name: String, manufacturer: String
        var gdtf: Data
        var modeName: String
        var leader: Int
        var calChoice: String?
        var matchMode: String?
        var eosPersonality: Int?
        var libChoice: String?
        var alias: String?
        var eosID: String?
        var custom: LibPersonality?
    }
    var version = 1
    var fixtures: [Fx] = []
    var step = 10.0
    var steps: [String: Double]? = nil
    var byType = true
    var off: [String] = []
    var gelSelection: [String] = []
    var gelStart = 1001, colorStart = 5001, beamStart = 5001
    var gelEnabled = true, gelLee = 0, gelRosco = 1, gelGam = 2, gelEcolour = 3, gelLoneWhole = true
    var numberOverride: [String: String] = [:]
    var labelOverride: [String: String]? = nil
    var showName = ""
    var seenOptional: [String]? = nil
    var rigPresets: [RigPreset]? = nil
    var rigTypes: [String: RigType]? = nil
    var name: String?
    var showText: String?
    var archive: [ArchiveItem]? = nil
    var macros: [MacroItem]? = nil
}

extension AppModel {
    static var projectType: UTType { UTType("com.autopalette.gpp") ?? UTType(filenameExtension: "gpp") ?? .json }
    static var legacyType: UTType { UTType("com.autopalette.legacy") ?? UTType(filenameExtension: "autopalette") ?? .json }

    var projectName: String {
        if let n = customName, !n.isEmpty { return n }
        return projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled Show"
    }

    func makeProject() -> ProjectFile {
        var p = ProjectFile()
        for f in loaded {
            guard let data = f.item.eosID != nil ? Data() : try? library.data(for: f.item) else { continue }
            p.fixtures.append(.init(id: f.id, fileName: f.item.fileName, name: f.item.name, manufacturer: f.item.manufacturer, gdtf: data,
                                    modeName: f.modeName, leader: f.leader, calChoice: f.calChoice, matchMode: f.matchMode, eosPersonality: f.eosPersonality, libChoice: f.libChoice, alias: f.alias, eosID: f.item.eosID, custom: f.custom))
        }
        p.step = step; p.steps = steps; p.byType = byType; p.off = Array(off); p.gelSelection = Array(gelSelection)
        p.gelStart = gelStart; p.colorStart = colorStart; p.beamStart = beamStart
        let n = gelNumbering
        p.gelEnabled = n.enabled; p.gelLee = n.lee; p.gelRosco = n.rosco; p.gelGam = n.gam; p.gelEcolour = n.ecolour; p.gelLoneWhole = n.loneWhole
        p.numberOverride = numberOverride; p.labelOverride = labelOverride
        p.showName = eosShowFile; p.showText = eosShowText; p.name = customName
        p.archive = ArchiveStore.shared.items; p.macros = macros?.items; p.rigPresets = rig?.presets; p.rigTypes = rig?.types; p.seenOptional = Array(seenOptional)
        return p
    }

    func apply(_ p: ProjectFile) {
        closeAll(); clearShow()
        savedHash = nil; unsaved = false
        var items: [LibraryItem] = []
        for f in p.fixtures {
            if let eid = f.eosID {
                if let entry = entryByID[eid] { items.append(library.addEos(entry)) }
                else { setStatus("\(f.name): the Eos fixture library isn't loaded. Load it in Settings, then reopen the show.", error: true) }
                continue
            }
            do {
                let fx = try GDTF.load(data: f.gdtf)
                items.append(try library.add(data: f.gdtf, fileName: f.fileName, fixture: fx))
            } catch { setStatus("\(f.fileName): \(error.localizedDescription)", error: true) }
        }
        step = p.step; steps = p.steps ?? [:]; byType = true
        colorStart = p.colorStart; beamStart = p.beamStart; gelStart = p.gelStart
        gelNumbering = GelNumbering(enabled: p.gelEnabled, lee: p.gelLee, rosco: p.gelRosco, gam: p.gelGam, loneWhole: p.gelLoneWhole, ecolour: p.gelEcolour)
        if let t = p.showText {
            let show = EosASCII.parse(t)
            EosShowNames.table = show.paramNames
            eosShow = show; eosShowFile = p.showName; eosShowText = t
        }
        show(items)
        for f in p.fixtures {
            if let i = loaded.firstIndex(where: { $0.id == f.id }) {
                loaded[i].modeName = f.modeName; loaded[i].leader = f.leader
                loaded[i].calChoice = f.calChoice; loaded[i].matchMode = f.matchMode; loaded[i].eosPersonality = f.eosPersonality; loaded[i].libChoice = f.libChoice; loaded[i].alias = f.alias; loaded[i].custom = f.custom
            }
        }
        Self.separateLeaders(&loaded)
        customName = p.name
        ArchiveStore.shared.items = p.archive ?? []
        macros?.items = p.macros ?? []   // a show without macros has none, whatever the last show left behind
        if let rp = p.rigPresets { rig?.presets = rp }
        if let rt = p.rigTypes { rig?.types = KeyMigration.steps(rt) }
        off = Set(KeyMigration.keys(p.off)); seenOptional = Set(KeyMigration.keys(p.seenOptional ?? [])); markNewOptionals()
        gelSelection = Set(p.gelSelection)
        numberOverride = KeyMigration.keys(p.numberOverride); labelOverride = KeyMigration.keys(p.labelOverride ?? [:])
        objectWillChange.send()
    }

    /// New Show from anywhere: the show is named and given its file first, then everything is saved into that file as you work.
    func requestNewShow(from template: PaletteTemplate? = nil) {
        pendingTemplate = template
        if projectURL == nil && !library.items.isEmpty {   // an old unsaved session: its fixtures would be lost
            Dialog.confirm(title: "Start a New Show?", message: "The fixtures currently loaded are not saved in a show file and will be removed.",
                           button: "Clear Fixtures and Start New", destructive: true) { [self] in chooseNewShow() }
        } else { chooseNewShow() }
    }

    private func chooseNewShow() {
        #if canImport(AppKit)
        Dialog.save(name: "", types: [Self.projectType], title: "New Show", prompt: "Create") { [self] url in begin(show: url) }
        #else
        Dialog.prompt(title: "New Show", message: "Name the show. It saves in the app's folder in Files as you work.", placeholder: "Show Name", button: "Create") { [self] text in
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            guard !name.isEmpty else { return }
            begin(show: Platform.showsFolder.appendingPathComponent(name + ".gpp"))
        }
        #endif
    }

    private func begin(show url: URL) {
        newProject()
        if url.startAccessingSecurityScopedResource() {
            if let old = scopedProject, old != url { old.stopAccessingSecurityScopedResource() }
            scopedProject = url
        }
        customName = url.deletingPathExtension().lastPathComponent
        if let t = pendingTemplate { apply(t); pendingTemplate = nil }
        write(to: url)
        startOpen = false
        startBackups()
    }

    // MARK: backups (kept in the app's own folder, ten per show)

    private var backupRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AutoPalette/Backups", isDirectory: true)
    }
    private func backupFolder() -> URL? {
        guard let url = projectURL else { return nil }
        let safe = url.deletingPathExtension().lastPathComponent.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        return backupRoot.appendingPathComponent(safe, isDirectory: true)
    }

    /// The date and time part of a backup's file name ("Show Name 2026-12-06 18.05.31").
    static func backupStamp(_ url: URL) -> String { String(url.deletingPathExtension().lastPathComponent.suffix(19)) }

    func refreshBackups() {
        guard let dir = backupFolder() else { backupList = []; return }
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        backupList = files.filter { $0.pathExtension == "gpp" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Copies the open show into the backup folder, unless nothing has changed since the last copy.
    func backUp() {
        guard projectURL != nil, let dir = backupFolder() else { return }
        // The timer wakes the app every fifteen minutes; if the show hasn't been written since the last backup there is nothing new to keep.
        if let h = lastWriteHash, h == lastBackupHash { return }
        guard let data = try? JSONEncoder().encode(makeProject()) else { return }
        lastBackupHash = lastWriteHash
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        refreshBackups()
        if let last = backupList.first, (try? Data(contentsOf: last)) == data { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        try? data.write(to: dir.appendingPathComponent("\(dir.lastPathComponent) \(f.string(from: Date())).gpp"), options: .atomic)
        refreshBackups()
        for old in backupList.dropFirst(10) { try? FileManager.default.removeItem(at: old) }
        refreshBackups()
    }

    /// A backup when a show opens, then one every fifteen minutes while it stays open.
    func startBackups() {
        backUp()
        backupTimer?.invalidate()
        backupTimer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.backUp() } }
    }

    func restore(backup: URL) {
        guard let url = projectURL, let p = try? JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: backup)) else {
            setStatus("Couldn't read that backup. It may be damaged, so try an older one.", error: true); return
        }
        Dialog.confirm(title: "Revert to This Backup?", message: "The show goes back to how it was at \(Self.backupStamp(backup)). Its current state is backed up first.", button: "Revert") { [self] in
            backUp()
            apply(p)
            write(to: url, quiet: true)
            setStatus("Reverted to backup")
        }
    }

    /// Saves a copy of the open show under a new name and leaves this one open.
    func duplicateShow() {
        Dialog.save(name: projectName + " Copy.gpp", types: [Self.projectType], title: "Duplicate Show", prompt: "Duplicate") { [self] url in
            write(to: url, quiet: true)
            RecentShows.add(url)
            setStatus("Saved a copy as \(url.deletingPathExtension().lastPathComponent)")
        }
    }

    func newProject() {
        closeAll(); clearShow()
        savedHash = nil; unsaved = false
        for item in library.items { library.remove(item) }   // the fixture list belongs to the show
        NotificationCenter.default.post(name: .newShow, object: nil)
        ArchiveStore.shared.items = []
        off = []; gelSelection = []; numberOverride = [:]; labelOverride = [:]; customName = nil
        step = 10; byType = true; colorStart = 5001; beamStart = 5001; gelStart = 1001; gelNumbering = GelNumbering()
        projectURL = nil
        UserDefaults.standard.removeObject(forKey: "lastProject")
        startOpen = false
    }

    func openProject() {
        Dialog.open(types: [Self.projectType, Self.legacyType]) { [self] url in openProject(url: url) }
    }

    func openProject(url: URL) { withBusy(String(localized: "Opening Show…")) { self.openProjectNow(url: url) } }

    private func openProjectNow(url: URL) {
        // Keep access to the file for as long as it is the open show, so changes can be saved back to it.
        if url.startAccessingSecurityScopedResource() {
            if let old = scopedProject, old != url { old.stopAccessingSecurityScopedResource() }
            scopedProject = url
        }
        do {
            let p = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: url))
            apply(p)
            remember(url)
            startOpen = false
            startBackups()
        } catch { setStatus("Couldn't open \(url.lastPathComponent): \(error.localizedDescription) Check it is a Genius Palette Pro show.", error: true) }
    }

    func saveProject() {
        if let url = projectURL { write(to: url) } else { saveProjectAs() }
    }

    func saveProjectAs() {
        #if canImport(AppKit)
        Dialog.save(name: projectName + ".gpp", types: [Self.projectType]) { [self] url in write(to: url) }
        #else
        duplicateShow()   // on the iPad the show lives in the app's folder; Save As is a copy to wherever the user chooses
        #endif
    }

    /// The same save as `write(quiet: true)`, but the encoding, comparing and disk write happen off the main thread, and nothing is written
    /// when the show is identical to what is already on disk. Used for the automatic saves while you work.
    private func autosave(to url: URL) {
        if autosaving { autosavePending = true; return }
        autosaving = true
        let project = makeProject()
        let last = lastWriteHash
        Task.detached(priority: .utility) { [weak self] in
            let enc = JSONEncoder()
            enc.outputFormatting = .sortedKeys
            let (hash, failure): (Int?, String?) = {
                do {
                    let data = try enc.encode(project)
                    let h = data.hashValue
                    if h != last {
                        do { try data.write(to: url, options: .atomic) } catch { try data.write(to: url) }
                    }
                    return (h, nil)
                } catch { return (nil, error.localizedDescription) }
            }()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.autosaving = false
                if let failure { self.setStatus("Couldn't save \(url.lastPathComponent): \(failure) Check the disk has room and the file isn't locked, or use Save Show As.", error: true) }
                else if let h = hash {
                    self.lastWriteHash = h
                    if self.savedHash == nil { self.savedHash = h }
                    let dirty = h != self.savedHash
                    if dirty != self.unsaved { self.unsaved = dirty }
                }
                if self.autosavePending { self.autosavePending = false; self.autosave(to: url) }
            }
        }
    }

    private func write(to url: URL, quiet: Bool = false) {
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = .sortedKeys   // the same show always encodes the same, so the * can compare
            let data = try enc.encode(makeProject())
            do { try data.write(to: url, options: .atomic) }
            catch { try data.write(to: url) }   // the sandbox can refuse the temporary file an atomic write needs
            if !quiet { remember(url); setStatus("Saved \(url.lastPathComponent)") }
            // The file is kept current as you work; the * only tells you whether you have pressed Save since the last change.
            let h = data.hashValue
            lastWriteHash = h
            if !quiet || savedHash == nil { savedHash = h }
            let dirty = h != savedHash
            if dirty != unsaved { unsaved = dirty }
        } catch { setStatus("Couldn't save \(url.lastPathComponent): \(error.localizedDescription) Check the disk has room and the file isn't locked, or use Save Show As.", error: true) }
    }

    private func remember(_ url: URL) {
        projectURL = url
        if let b = try? url.bookmarkData(options: .scoped) { UserDefaults.standard.set(b, forKey: "lastProject") }
        RecentShows.add(url)
    }

    /// Reopens the project that was open when the app last quit.
    func reopenLast() {
        guard projectURL == nil, loaded.isEmpty, let b = UserDefaults.standard.data(forKey: "lastProject") else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: b, options: .scoped, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else { return }
        openProject(url: url)
    }
}
/// Everything about the palettes that isn't the fixture list, remembered between launches without needing a saved project file.
struct SessionState: Codable {
    var step = 10.0, byType = true
    var steps: [String: Double]? = nil
    var off: [String] = [], gelSelection: [String] = []
    var gelStart = 1001, colorStart = 5001, beamStart = 5001
    var gelEnabled = true, gelLee = 0, gelRosco = 1, gelGam = 2, gelEcolour = 3, gelLoneWhole = true
    var numberOverride: [String: String] = [:], labelOverride: [String: String] = [:]
    var name: String?
    var seenOptional: [String]? = nil
}

extension AppModel {
    func saveSession(final: Bool = false) {
        guard sessionReady else { return }
        // An open show saves back into its own file, so nothing is lost if you forget to press Save.
        if let url = projectURL, UserDefaults.standard.object(forKey: "autosave") as? Bool ?? true {
            if final { write(to: url, quiet: true) } else { autosave(to: url) }
        }
        let n = gelNumbering
        let st = SessionState(step: step, byType: byType, steps: steps, off: Array(off), gelSelection: Array(gelSelection),
                              gelStart: gelStart, colorStart: colorStart, beamStart: beamStart,
                              gelEnabled: n.enabled, gelLee: n.lee, gelRosco: n.rosco, gelGam: n.gam, gelEcolour: n.ecolour, gelLoneWhole: n.loneWhole,
                              numberOverride: numberOverride, labelOverride: labelOverride, name: customName, seenOptional: Array(seenOptional))
        if let d = try? JSONEncoder().encode(st) { UserDefaults.standard.set(d, forKey: "session.v1") }
    }

    /// Call after the fixtures are on screen.
    func restoreSession() {
        defer { sessionReady = true }
        guard projectURL == nil, let d = UserDefaults.standard.data(forKey: "session.v1"),
              let st = try? JSONDecoder().decode(SessionState.self, from: d) else { return }
        step = st.step; steps = st.steps ?? [:]; byType = true
        colorStart = st.colorStart; beamStart = st.beamStart; gelStart = st.gelStart
        gelNumbering = GelNumbering(enabled: st.gelEnabled, lee: st.gelLee, rosco: st.gelRosco, gam: st.gelGam, loneWhole: st.gelLoneWhole, ecolour: st.gelEcolour)
        off = Set(KeyMigration.keys(st.off)); seenOptional = Set(KeyMigration.keys(st.seenOptional ?? [])); markNewOptionals()
        gelSelection = Set(st.gelSelection)
        numberOverride = KeyMigration.keys(st.numberOverride); labelOverride = KeyMigration.keys(st.labelOverride)
        customName = st.name
        attachLastShow()
        objectWillChange.send()
    }

    /// The session carries the show's current state; the show's own file just has to be the place autosave writes to again.
    private func attachLastShow() {
        guard projectURL == nil, let b = UserDefaults.standard.data(forKey: "lastProject") else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: b, options: .scoped, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path), url.startAccessingSecurityScopedResource() else { return }
        scopedProject = url
        projectURL = url
        // The rig check's presets live in the app's settings between launches. If those came up empty but the show file has them, take the file's.
        if let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(ProjectFile.self, from: data) {
            // The archive and macros aren't kept between launches anywhere but the show file, so they come back from it.
            if ArchiveStore.shared.items.isEmpty, let a = file.archive, !a.isEmpty { ArchiveStore.shared.items = a }
            if (macros?.items.isEmpty ?? false), let mm = file.macros, !mm.isEmpty { macros?.items = mm }
            if (rig?.presets.isEmpty ?? false), let rp = file.rigPresets, !rp.isEmpty { rig?.presets = rp }
            if let rt = file.rigTypes, (rig?.types.values.allSatisfy { $0.steps.isEmpty } ?? false), rt.values.contains(where: { !$0.steps.isEmpty }) { rig?.types = KeyMigration.steps(rt) }
        }
        startBackups()
    }
}

extension Notification.Name { static let newShow = Notification.Name("newShow") }
