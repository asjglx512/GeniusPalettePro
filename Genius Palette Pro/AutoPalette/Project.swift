import SwiftUI
import AppKit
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
                else { setStatus("\(f.name): Eos library not loaded", error: true) }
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
    func requestNewShow() {
        if projectURL == nil && !library.items.isEmpty {   // an old unsaved session: its fixtures would be lost
            let a = NSAlert()
            a.messageText = "Start a New Show?"
            a.informativeText = "The fixtures currently loaded are not saved in a show file and will be removed."
            a.addButton(withTitle: "Clear Fixtures and Start New").hasDestructiveAction = true
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.projectType]
        panel.title = "New Show"
        panel.message = "Name the show. It saves to this file as you work."
        panel.prompt = "Create"
        panel.nameFieldLabel = "Show Name"
        panel.nameFieldStringValue = ""
        guard panel.runModal() == .OK, let url = panel.url else { return }
        newProject()
        if url.startAccessingSecurityScopedResource() {
            if let old = scopedProject, old != url { old.stopAccessingSecurityScopedResource() }
            scopedProject = url
        }
        customName = url.deletingPathExtension().lastPathComponent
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
        guard projectURL != nil, let dir = backupFolder(), let data = try? JSONEncoder().encode(makeProject()) else { return }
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
            setStatus("Couldn't read that backup", error: true); return
        }
        let a = NSAlert()
        a.messageText = "Revert to This Backup?"
        a.informativeText = "The show goes back to how it was at \(Self.backupStamp(backup)). Its current state is backed up first."
        a.addButton(withTitle: "Revert")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        backUp()
        apply(p)
        write(to: url, quiet: true)
        setStatus("Reverted to backup")
    }

    /// Saves a copy of the open show under a new name and leaves this one open.
    func duplicateShow() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.projectType]
        panel.title = "Duplicate Show"
        panel.prompt = "Duplicate"
        panel.nameFieldLabel = "Show Name"
        panel.nameFieldStringValue = projectName + " Copy"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        write(to: url, quiet: true)
        RecentShows.add(url)
        setStatus("Saved a copy as \(url.deletingPathExtension().lastPathComponent)")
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
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.projectType, Self.legacyType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProject(url: url)
    }

    func openProject(url: URL) {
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
        } catch { setStatus("Couldn't open \(url.lastPathComponent): \(error.localizedDescription)", error: true) }
    }

    func saveProject() {
        if let url = projectURL { write(to: url) } else { saveProjectAs() }
    }

    func saveProjectAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.projectType]
        panel.nameFieldStringValue = projectName + ".gpp"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        write(to: url)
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
            if !quiet || savedHash == nil { savedHash = h }
            let dirty = h != savedHash
            if dirty != unsaved { unsaved = dirty }
        } catch { setStatus("Couldn't save \(url.lastPathComponent): \(error.localizedDescription)", error: true) }
    }

    private func remember(_ url: URL) {
        projectURL = url
        if let b = try? url.bookmarkData(options: .withSecurityScope) { UserDefaults.standard.set(b, forKey: "lastProject") }
        RecentShows.add(url)
    }

    /// Reopens the project that was open when the app last quit.
    func reopenLast() {
        guard projectURL == nil, loaded.isEmpty, let b = UserDefaults.standard.data(forKey: "lastProject") else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: b, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale),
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
    func saveSession() {
        guard sessionReady else { return }
        // An open show saves back into its own file, so nothing is lost if you forget to press Save.
        if let url = projectURL { write(to: url, quiet: true) }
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
        guard let url = try? URL(resolvingBookmarkData: b, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path), url.startAccessingSecurityScopedResource() else { return }
        scopedProject = url
        projectURL = url
        // The rig check's presets live in the app's settings between launches. If those came up empty but the show file has them, take the file's.
        if let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(ProjectFile.self, from: data) {
            if (rig?.presets.isEmpty ?? false), let rp = file.rigPresets, !rp.isEmpty { rig?.presets = rp }
            if let rt = file.rigTypes, (rig?.types.values.allSatisfy { $0.steps.isEmpty } ?? false), rt.values.contains(where: { !$0.steps.isEmpty }) { rig?.types = KeyMigration.steps(rt) }
        }
        startBackups()
    }
}

extension Notification.Name { static let newShow = Notification.Name("newShow") }
