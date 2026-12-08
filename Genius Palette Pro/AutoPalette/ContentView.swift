import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @EnvironmentObject var macroLib: MacroLibrary
    @State private var pickingLibrary = false
    @State private var importing = false
    @State private var menuImporting = false
    @State private var pendingImport: [URL] = []
    @State private var dropTargeted = false
    @State private var archiveWizard: ArchiveWizardKind?
    @State private var firstRun = false
    @State private var quickOpen = false

    private var gdtfType: UTType { UTType(filenameExtension: "gdtf") ?? .data }

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(importing: $importing).frame(minWidth: 220)
                .settingsCog()
                .navigationSplitViewColumnWidth(min: 220, ideal: 300, max: 460)
                #if canImport(AppKit)
        .toolbar(removing: .sidebarToggle)
        #endif
        } detail: {
            Group {
                if [.macros, .rig, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) { showArea } else if !m.hasFixtures { VStack(spacing: 0) { welcome; if !m.library.items.isEmpty { Divider().overlay(Theme.hairline); GlobalBar() } } } else { workspace }
            }
            .safeAreaInset(edge: .top, spacing: 0) { WorkflowBar() }
            // Dropped files only go to the detail side: a drop target over the sidebar stops its rows being dragged into a new order.
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard !providers.isEmpty else { return false }
            var urls: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { urls.append(url); group.leave() } } else { group.leave() }
                }
            }
            group.notify(queue: .main) { m.load(urls: urls) }
            return true
        }
            .overlay { if dropTargeted { RoundedRectangle(cornerRadius: Theme.crCard).stroke(Color.accentColor, lineWidth: 3).padding(6).allowsHitTesting(false) } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [gdtfType, .zip, .data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { m.load(urls: urls) }
        }
        .fileImporter(isPresented: $menuImporting, allowedContentTypes: [gdtfType, .data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { pendingImport = urls }
        }
        .confirmationDialog("Import Into", isPresented: Binding(get: { !pendingImport.isEmpty }, set: { if !$0 { pendingImport = [] } }), titleVisibility: .visible) {
            Button("Library") { m.importGDTF(urls: pendingImport, to: .library); pendingImport = [] }
            Button("Show") { m.importGDTF(urls: pendingImport, to: .show); pendingImport = [] }
            Button("Both") { m.importGDTF(urls: pendingImport, to: .both); pendingImport = [] }
            Button("Cancel", role: .cancel) { pendingImport = [] }
        }
        .navigationTitle("")
        .overlay { if m.startOpen { StartView() } }
        #if canImport(AppKit)
        .toolbar(removing: .sidebarToggle)
        #endif
        .toolbar {
            #if canImport(AppKit)
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .principal) { ShowTitle() }.sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .principal) { ShowTitle() }
            }
            #else
            ToolbarItem(placement: .principal) { ShowTitle() }
            #endif
        }
        .settingsSheet()
        .sheet(isPresented: $firstRun) { FirstRunSetup().environmentObject(m) }
        .onReceive(NotificationCenter.default.publisher(for: .showSetup)) { _ in firstRun = true }
        .sheet(isPresented: $m.showEosPicker) { EosLibraryPicker().environmentObject(m) }
        .sheet(isPresented: $quickOpen) { QuickOpen().environmentObject(m).environmentObject(macroLib) }
        .onReceive(NotificationCenter.default.publisher(for: .quickOpen)) { _ in quickOpen = true }
        .overlay(alignment: .bottomTrailing) {
            if m.calBusy || m.busyText != nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(m.busyText ?? String(localized: "Reading Eos Library…")).font(.callout)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(Theme.panel)).overlay(Capsule().stroke(Theme.hairline))
                .padding(16).transition(.opacity)
            }
        }
        .sheet(item: $m.exportReceipt) { r in ExportReceiptView(receipt: r).environmentObject(m) }
        .sheet(isPresented: Binding(get: { !m.channelSetup.isEmpty }, set: { if !$0 { m.channelSetup = [] } })) { FixtureChannelSetup().environmentObject(m).environmentObject(rig) }
        .sheet(isPresented: $m.showGDTFPicker) { GDTFLibraryPicker(store: m.gdtfStore, share: m.share).environmentObject(m) }
        .onOpenURL { m.rig = rig; m.macros = macroLib; m.openProject(url: $0) }
        .onReceive(rig.objectWillChange.debounce(for: .seconds(AppModel.saveDelay), scheduler: DispatchQueue.main)) { _ in m.saveSession() }
        .onReceive(macroLib.objectWillChange.debounce(for: .seconds(AppModel.saveDelay), scheduler: DispatchQueue.main)) { _ in m.saveSession() }
        .onReceive(NotificationCenter.default.publisher(for: Platform.terminateNotification)) { _ in m.saveSession(final: true) }
        .onAppear { m.rig = rig; m.macros = macroLib; if m.loaded.isEmpty && !m.library.items.isEmpty { m.show(m.library.items) }; m.restoreSession(); if !UserDefaults.standard.bool(forKey: "onboarded") && m.fixtureIndex.isEmpty { firstRun = true } }
        .onReceive(NotificationCenter.default.publisher(for: .openGDTF)) { _ in menuImporting = true }
        .onReceive(NotificationCenter.default.publisher(for: .archiveImport)) { _ in archiveWizard = .importing }
        .sheet(item: $archiveWizard) { k in
            if k == .importing { ArchiveImportWizard().environmentObject(m) } else { ArchiveExportWizard().environmentObject(m) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .newShow)) { _ in rig.types = [:]; rig.presets = []; rig.selected = nil; rig.sidebarPick = nil }
        .onReceive(NotificationCenter.default.publisher(for: .needLicence)) { _ in openWindow(id: "licence") }
    }

    // MARK: welcome

    private var welcome: some View {
        VStack(spacing: 16) {
            BrandMark(height: 110)
            Text("Genius Palette Pro").font(.system(size: 26, weight: .semibold))
            if m.fixtureIndex.isEmpty {
                Button(m.calBusy ? "Reading library…" : "Load Eos Fixture Library") { pickingLibrary = true }
                    .buttonStyle(EosKeyPrimary()).disabled(m.calBusy).frame(width: 240)
            } else {
                Button("Add Fixtures") { m.showEosPicker = true }.buttonStyle(EosKeyPrimary()).frame(width: 240)
                Button("Add a GDTF") { importing = true }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.callout)
            }
            if !m.status.isEmpty { Text(m.status).font(.caption).foregroundStyle(m.statusIsError ? .red : .secondary) }
        }
        .fileImporter(isPresented: $pickingLibrary, allowedContentTypes: [.zip]) { r in
            if case .success(let url) = r { m.importCalibration(url: url) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: workspace

    /// Show-level tools that don't belong to any one fixture.
    private var showArea: some View {
        VStack(spacing: 0) {
            HStack {
                Text(m.tab == .macros ? "Macros" : m.tab == .archive ? "Archive" : m.tab == .presets ? "Presets" : m.tab == .focus ? "Focus Palettes" : m.tab == .intensity ? "Intensity Palettes" : m.tab == .colourref ? "Color Palettes" : m.tab == .beamref ? "Beam Palettes" : "Rig Check").font(.title2.bold())
                Spacer()
            }.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            Divider()
            if m.tab == .macros { MacrosView() }
            else if m.tab == .archive { ArchiveView() }
            else if m.tab == .presets { PresetsView(mode: .presets) }
            else if m.tab == .focus { PresetsView(mode: .focus) }
            else if m.tab == .intensity { PresetsView(mode: .intensity) }
            else if m.tab == .colourref { PresetsView(mode: .colour) }
            else if m.tab == .beamref { PresetsView(mode: .beam) }
            else if m.hasFixtures { RigCheckView() }
            else { Text("No Fixtures").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            Divider().overlay(Theme.hairline)
            GlobalBar()
        }
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            workspaceTop
            Divider().overlay(Theme.hairline)
            GlobalBar()
        }
    }

    private var workspaceTop: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                header
                TabStrip().padding(.horizontal, 16).padding(.bottom, 10)
                Divider()
                if m.tab == .fixture {
                    FixturePalettes()
                } else if m.tab == .gels {
                    GelView()
                } else if m.tab == .presets {
                    PresetsView()
                } else {
                    PreviewView()
                }
            }
            Divider()
            ExportPanel().frame(width: 310)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                if m.loaded.count > 1 {
                    Text(m.loaded.count == m.library.items.count ? "Whole Show" : "\(m.loaded.count) fixtures").font(.title2.bold())
                } else if let f = m.loaded.first {
                    HStack(spacing: 8) {
                        Text(f.item.name.isEmpty ? f.item.fileName : f.item.name).font(.title2.bold()).lineLimit(1)
                        if let e = m.libEntry(for: 0), m.isCalibrated(e) { CIEMark(dark: false).help("ETC Color Calibrated") }
                    }
                    Text(m.maker(for: f.item)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(height: 44, alignment: .topLeading)   // same height with or without the maker line, so the tabs never move between fixtures
            Spacer()
        }
        .padding(16)
    }
}

// MARK: - library

/// Workflow mode: where you are in the four steps, and a button for the next one.
struct WorkflowBar: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @AppStorage("uiMode") private var uiMode = "standard"

    private var step: Int? {
        if m.tab == .rig { return 3 }
        if [.macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) { return nil }
        return m.library.items.isEmpty ? 1 : 2
    }

    var body: some View {
        if uiMode == "workflow", let n = step {
            let titles: [LocalizedStringKey] = ["Add Fixtures", "Review Palettes", "Rig Check", "Export"]
            let next: [LocalizedStringKey] = ["Next: Review Palettes", "Next: Rig Check", "Next: Export", "Next: Export"]
            VStack(spacing: 0) {
                HStack {
                    Text("Step \(n) Of 4").font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim)
                    Text(titles[n - 1]).font(.system(size: Theme.fTitle, weight: .semibold))
                    Spacer()
                    Button {
                        switch n {
                        case 1: if m.library.items.isEmpty { m.showEosPicker = true } else { m.tab = .fixture; m.show(m.library.items) }
                        case 2:
                            let picked = m.loaded.count == 1 && m.library.items.count > 1 ? m.loaded.first?.id : nil
                            if m.loaded.count != m.library.items.count { m.show(m.library.items) }
                            rig.sidebarPick = picked; rig.selected = picked
                            m.tab = .rig
                        default: NotificationCenter.default.post(name: .startExport, object: nil)
                        }
                    } label: { Text(next[n - 1]).padding(.horizontal, 16) }.buttonStyle(EosKeyPrimary()).fixedSize()
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
                Divider().overlay(Theme.hairline)
            }
            .background(Theme.panel)
        }
    }
}

struct LibrarySidebar: View {
    @EnvironmentObject var rig: RigCheckModel
    @State private var lastPicked: String?
    @FocusState private var searchFocused: Bool
    @AppStorage("gdtfShareUnlocked") private var gdtfShareOn = false
    @EnvironmentObject var m: AppModel
    @Binding var importing: Bool
    @State private var search = ""
    @State private var propsID: String?
    @State private var removing: LibraryItem?

    @AppStorage("sidebarSort") private var sort = "manual"
    @AppStorage("uiMode") private var uiMode = "standard"
    private var workflow: Bool { uiMode == "workflow" }

    private var items: [LibraryItem] {
        var out = search.isEmpty ? m.library.items : m.library.items.filter { $0.displayName.localizedCaseInsensitiveContains(search) }
        func cmp(_ a: String, _ b: String) -> Bool { a.localizedCaseInsensitiveCompare(b) == .orderedAscending }
        switch sort {
        case "name": out.sort { cmp($0.name, $1.name) }
        case "maker": out.sort { m.maker(for: $0).localizedCaseInsensitiveCompare(m.maker(for: $1)) == .orderedSame ? cmp($0.name, $1.name) : cmp(m.maker(for: $0), m.maker(for: $1)) }
        case "gdtf", "eos":
            let first = sort == "eos"
            out.sort { ($0.eosID != nil) == ($1.eosID != nil) ? cmp($0.name, $1.name) : (($0.eosID != nil) == first) }
        default: break
        }
        return out
    }

    private func showRow(_ title: LocalizedStringKey, _ icon: String, _ tab: AppModel.Tab) -> some View {
        let on = m.tab == tab
        return HStack(spacing: 10) {
            if icon.hasPrefix("text:") {
                Text(icon.dropFirst(5)).font(.system(size: Theme.fBody, weight: .bold)).frame(width: 34).foregroundStyle(on ? Theme.accent : .secondary)
            } else {
                Image(systemName: icon).frame(width: 34).foregroundStyle(on ? Theme.accent : .secondary)
            }
            Text(title).fontWeight(on ? .semibold : .regular)
            Spacer()
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.accent.opacity(0.16) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { if tab == .rig { openRig() } else { m.tab = tab } }
        .listRowBackground(Color.clear)
    }

    /// Rig Check opens on the whole show so any fixture can be picked inside it; a fixture already picked in the sidebar is the one shown.
    private func openRig() {
        let picked = m.loaded.count == 1 && m.library.items.count > 1 ? m.loaded.first?.id : nil
        if m.loaded.count != m.library.items.count { m.show(m.library.items) }
        rig.sidebarPick = picked
        rig.selected = picked
        m.tab = .rig
    }

    private func stepRow(_ n: Int, _ title: LocalizedStringKey, sub: LocalizedStringKey, done: Bool, on: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(done ? Theme.accent : (on ? Color.white : Color.clear))
                Circle().stroke(done || on ? Color.clear : Theme.inkFaint, lineWidth: 1)
                if done { Image(systemName: "checkmark").font(.system(size: Theme.fCaption, weight: .bold)).foregroundStyle(Theme.onAccent) }
                else { Text("\(n)").font(.system(size: Theme.fSmall)).foregroundStyle(on ? Theme.accent : Theme.inkDim) }
            }.frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(on ? .semibold : .regular)
                Text(sub).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 6).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.accent.opacity(0.16) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder private var fixtureRows: some View {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        Group {
                            if let img = m.library.thumbnail(for: item) { Image(platformImage: img).resizable().scaledToFit() }
                            else { Image(systemName: "lightbulb.max").foregroundStyle(.secondary) }
                        }.frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name.isEmpty ? item.fileName : item.name).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 5) {
                                Text(m.maker(for: item)).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                if let eid = item.eosID, let e = (m.loaded.firstIndex { $0.item.id == item.id }.flatMap { m.libEntry(for: $0) }) ?? m.entryByID[eid], m.isCalibrated(e) {
                                    CIEMark(dark: false).scaleEffect(0.8).frame(width: 12, height: 12).help("ETC Color Calibrated")
                                }
                            }
                        }
                        Spacer(minLength: 4)
                        let eos = item.eosID != nil
                        Text(eos ? "EOS" : "GDTF").font(.system(size: Theme.fMicro, weight: .bold)).tracking(0.5)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .foregroundStyle(eos ? Theme.accent : Color(red: 0.45, green: 0.70, blue: 0.95))
                            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke((eos ? Theme.accent : Color(red: 0.45, green: 0.70, blue: 0.95)).opacity(0.7), lineWidth: 1))
                    }
                    .padding(.vertical, workflow ? 8 : 5)
                    .contentShape(Rectangle())
                    .tag(item.id)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { Perf.log.notice("double-click"); m.ensureLoaded(item); Perf.log.notice("ensureLoaded done"); propsID = item.id })
                    .simultaneousGesture(TapGesture().onEnded {
                        guard m.tab == .rig else {
                            // Elsewhere, clicking the one selected fixture again lets go of it.
                            if ![.macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab), lastPicked == item.id, m.selectedIDs == [item.id] {
                                lastPicked = nil; m.show([])
                            } else { lastPicked = item.id }
                            return
                        }
                        if rig.sidebarPick == item.id { rig.sidebarPick = nil; rig.selected = nil } else { rig.sidebarPick = item.id; rig.selected = item.id }
                    })
                    .contextMenu {
                        Button("Properties") { m.ensureLoaded(item); propsID = item.id }
                        Divider()
                        Button("Remove from Library", role: .destructive) { removing = item }
                    }
                }
                .onMove(perform: sort == "manual" && search.isEmpty ? { from, to in m.library.move(from: from, to: to) } : nil)
    }

    var body: some View {
        List(selection: Binding<Set<String>>(get: {
            if m.tab == .rig { return rig.sidebarPick.map { [$0] } ?? [] }
            return m.loaded.count > 1 && m.loaded.count == m.library.items.count ? [] : m.selectedIDs
        }, set: { ids in
            // In Rig Check a fixture click picks that fixture's rig check and stays there.
            if m.tab == .rig { return }   // clicks are handled by the row so a picked fixture can be clicked again to let go
            if [.macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) { m.tab = .fixture }
            m.paletteType = .color   // a fixture always opens on its Colour palettes
            if m.tab == .gels || m.tab == .preview { m.tab = .fixture }
            m.show(m.library.items.filter { ids.contains($0.id) })
        })) {
            if workflow {
                Section("Workflow") {
                    stepRow(1, "Add Fixtures", sub: "\(m.library.items.count) In The Show", done: !m.library.items.isEmpty, on: false) { m.showEosPicker = true }
                    fixtureRows
                    stepRow(2, "Review Palettes", sub: "Colour And Beam", done: false, on: [.fixture, .gels, .preview].contains(m.tab)) { if m.tab == .rig || [.macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) { m.tab = .fixture }; if m.loaded.isEmpty { m.show(m.library.items) } }
                    stepRow(3, "Rig Check", sub: "Optional", done: false, on: m.tab == .rig) { openRig() }
                    stepRow(4, "Export", sub: "Eos ASCII", done: false, on: false) { NotificationCenter.default.post(name: .startExport, object: nil) }
                }
            }
            if !workflow {
            if m.library.items.count > 1 && search.isEmpty {
                Section("Show") {
                    if m.library.items.count > 1 && search.isEmpty {
                        let all = m.loaded.count == m.library.items.count && ![.rig, .macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab)
                        HStack(spacing: 10) {
                            Image(systemName: "theatermasks.fill").font(.system(size: 17)).frame(width: 34, height: 34).foregroundStyle(all ? Theme.accent : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Whole Show").fontWeight(.semibold)
                                Text("\(m.library.items.count) fixtures").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(all ? Theme.accent.opacity(0.16) : Color.clear))
                        .contentShape(Rectangle())
                        .onTapGesture { if [.rig, .macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) { m.tab = .fixture }; m.show(m.library.items) }
                        .listRowBackground(Color.clear)
                    }
                }
            }
            Section("Reference") {
                showRow("Presets", "text:PR", .presets)
                showRow("Focus Palettes", "text:FP", .focus)
                showRow("Intensity Palettes", "text:IP", .intensity)
                showRow("Color Palettes", "text:CP", .colourref)
                showRow("Beam Palettes", "text:BP", .beamref)
            }
            Section("Tools") {
                showRow("Rig Check", "playpause.fill", .rig)
                showRow("Macros", "text:M", .macros)
                showRow("Archive", "archivebox", .archive)
            }
            }
            if !workflow {
            Section("Fixtures") {
                fixtureRows
            }
            }
            if ![.macros, .presets, .focus, .intensity, .colourref, .beamref, .archive].contains(m.tab) {
                Color.clear.frame(height: 70).contentShape(Rectangle())
                    .onTapGesture { lastPicked = nil; if m.tab == .rig { rig.sidebarPick = nil; rig.selected = nil } else { m.show([]) } }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .accessibilityHidden(true)
            }
        }
        #if canImport(AppKit)
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searchFocused = true }
        .onDeleteCommand {
            let id: String? = m.tab == .rig ? rig.sidebarPick : (m.selectedIDs.count == 1 ? m.selectedIDs.first : nil)
            if let id, let item = m.library.items.first(where: { $0.id == id }) { removing = item }
        }
        #endif
        .confirmationDialog("Remove This Fixture From the Library?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove \(removing?.name ?? "Fixture")", role: .destructive) { if let r = removing { m.remove(r) }; removing = nil }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("It is taken out of the library and the show.") }
        .sheet(item: Binding(get: { propsID.map { PropsID(id: $0) } }, set: { propsID = $0?.id })) { p in FixtureProperties(id: p.id).environmentObject(m).environmentObject(rig) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if workflow {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Reference").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 4)
                        showRow("Presets", "text:PR", .presets).padding(.vertical, 4)
                        showRow("Focus Palettes", "text:FP", .focus).padding(.vertical, 4)
                        showRow("Intensity Palettes", "text:IP", .intensity).padding(.vertical, 4)
                        showRow("Color Palettes", "text:CP", .colourref).padding(.vertical, 4)
                        showRow("Beam Palettes", "text:BP", .beamref).padding(.vertical, 4)
                        showRow("Macros", "text:M", .macros).padding(.vertical, 4)
                        showRow("Archive", "archivebox", .archive).padding(.vertical, 4)
                    }
                    .font(.system(size: Theme.fTitle)).padding(.horizontal, 10).padding(.bottom, 8)
                }
                VStack(spacing: 0) {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: Theme.fSmall)).foregroundStyle(.secondary)
                    TextField("Search Fixtures", text: $search).textFieldStyle(.plain).focused($searchFocused)
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").accessibilityLabel("Clear Search") }.buttonStyle(.plain).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.tile))
                .padding(.horizontal, 10).padding(.top, 8)
                HStack(spacing: 6) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        Text("My Order").tag("manual")
                        Divider()
                        Text("A to Z").tag("name")
                        Text("Manufacturer").tag("maker")
                        Text("GDTF First").tag("gdtf")
                        Text("Eos First").tag("eos")
                    }.pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: Theme.fSmall, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.tile))
                        .contentShape(Rectangle())
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                Group {
                    if gdtfShareOn {
                        Menu {
                    Button("From the Eos Library") { m.showEosPicker = true }
                    if gdtfShareOn { Button("From the GDTF Library") { m.showGDTFPicker = true } }
                    Button("From a GDTF File") { importing = true }
                        } label: {
                    HStack {
                        Text("Add Fixture to Show").font(.system(size: Theme.fBody, weight: .semibold))
                        Spacer()
                        Image(systemName: "plus").font(.system(size: Theme.fSmall, weight: .semibold))
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.tile))
                    .contentShape(Rectangle())
                        }
                    } else {
                        Menu {
                    Button("From the Eos Library") { m.showEosPicker = true }
                    if gdtfShareOn { Button("From the GDTF Library") { m.showGDTFPicker = true } }
                    Button("From a GDTF File") { importing = true }
                        } label: {
                    HStack {
                        Text("Add Fixture to Show").font(.system(size: Theme.fBody, weight: .semibold))
                        Spacer()
                        Image(systemName: "plus").font(.system(size: Theme.fSmall, weight: .semibold))
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.tile))
                    .contentShape(Rectangle())
                        } primaryAction: { m.showEosPicker = true }
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                }
                .padding(10)
                }.background(Theme.panel)
            }
        }
    }
}

// MARK: - palettes

struct ThumbView: View {
    @EnvironmentObject var m: AppModel
    let thumb: Thumb?

    var body: some View {
        switch thumb {
        case .rgb(let r, let g, let b):
            Circle().fill(Color(red: r, green: g, blue: b)).overlay(Circle().stroke(.secondary.opacity(0.4)))
                .frame(width: 22, height: 22)
        case .gobo(let name):
            if let img = m.images[name] {
                Image(platformImage: img).resizable().scaledToFit().padding(2)
                    .background(Circle().fill(Theme.well)).clipShape(Circle())
                    .frame(width: 26, height: 26)
            } else { Color.clear.frame(width: 22, height: 22) }
        case nil:
            Color.clear.frame(width: 0, height: 22)
        }
    }
}

struct GroupCard: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    let name: String
    let palettes: [Palette]

    private var onCount: Int { palettes.filter { m.isOn($0) }.count }
    var flat = false
    var showTypeCount = true
    var picking = false   // Rig Check: a click picks the tile; switching on and off is in the context menu
    private var isCollapsed: Bool { !flat && m.collapsed.contains(name) }
    @State private var pendingOff: [Palette] = []

    private var pendingCues: Int { pendingOff.reduce(0) { $0 + rig.uses($1.slot) } }

    /// Switches palettes off, asking first when rig check cues use them.
    private func turnOff(_ ps: [Palette]) {
        if ps.contains(where: { rig.uses($0.slot) > 0 }) { pendingOff = ps } else { ps.forEach { m.set($0, false) } }
    }

    /// Click switches a palette on or off. Command-click picks tiles to drag into the Rig Check cue grid together; shift-click picks the run from the last pick.
    private func isRGB(_ p: Palette) -> Bool { if case .rgb? = p.thumb { return true }; return false }
    private func tileFill(_ p: Palette) -> AnyShapeStyle {
        if case .rgb(let r, let g, let b)? = p.thumb {
            let c = Color(red: r, green: g, blue: b)
            return AnyShapeStyle(c)
        }
        let base = p.type == .beam ? Theme.navy : Theme.tile
        return AnyShapeStyle(base)
    }
    private func tileInk(_ p: Palette) -> Color {
        guard case .rgb(let r, let g, let b)? = p.thumb else { return .white }
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.45 ? Color.black.opacity(0.85) : .white
    }

    private func tap(_ p: Palette, on: Bool) {
        let flags = Platform.held
        if flags.contains(.command) {
            if rig.pick.contains(p.slot) { rig.pick.remove(p.slot) } else { rig.pick.insert(p.slot) }
            rig.pickAnchor = p.slot
        } else if flags.contains(.shift), let a = rig.pickAnchor, let ia = palettes.firstIndex(where: { $0.slot == a }), let ib = palettes.firstIndex(where: { $0.slot == p.slot }) {
            rig.pick.formUnion(palettes[min(ia, ib)...max(ia, ib)].map(\.slot))
        } else if picking {
            if rig.pick == [p.slot] { rig.pick = []; rig.pickAnchor = nil } else { rig.pick = [p.slot]; rig.pickAnchor = p.slot }
        } else {
            rig.pick = []; rig.pickAnchor = nil
            if on { turnOff([p]) } else { m.set(p, true) }
        }
    }

    @State private var lastToggle = Date.distantPast
    /// One click switches the whole group; the second click of a double-click is ignored.
    private func toggleAll() {
        guard Date().timeIntervalSince(lastToggle) > 0.5 else { return }
        lastToggle = Date()
        if onCount == palettes.count { turnOff(palettes) } else { m.setGroup(palettes, true) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { toggleAll() } label: {
                    Image(systemName: onCount == palettes.count ? "checkmark.square.fill" : (onCount == 0 ? "square" : "minus.square.fill"))
                        .foregroundStyle(onCount == 0 ? Color.secondary : Color.accentColor)
                        .frame(width: 32, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Text(name).font(.system(size: Theme.fLabel, weight: .semibold))
                Spacer()
                Text("\(onCount) / \(palettes.count)").font(.caption).foregroundStyle(.secondary)
                if !flat { Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
            .onTapGesture { if flat { toggleAll() } else if isCollapsed { m.collapsed.remove(name) } else { m.collapsed.insert(name) } }

            if !isCollapsed {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118, maximum: 170), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
                    ForEach(palettes) { p in
                        let on = m.isOn(p)
                        Button { tap(p, on: on) } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: Theme.crCard).fill(tileFill(p))
                                VStack(spacing: 0) {
                                    Text(p.label).font(.system(size: Theme.fSmall, weight: .medium)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
                                        .foregroundStyle(tileInk(p)).padding(.horizontal, 5).padding(.top, 8)
                                    Spacer(minLength: 0)
                                }
                                if !isRGB(p) {
                                    HStack { ThumbView(thumb: p.thumb).scaleEffect(0.9); Spacer() }
                                        .frame(maxHeight: .infinity, alignment: .bottom).padding(5)
                                }
                                if p.native {
                                    Image(systemName: "star.fill").font(.system(size: Theme.fMicro)).foregroundStyle(tileInk(p)).padding(5)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .help("Native emitter")
                                }
                                if showTypeCount && Set(p.values.map(\.fixture)).count > 1 {
                                    Text("\(Set(p.values.map(\.fixture)).count)×").font(.system(size: Theme.fMicro, weight: .bold))
                                        .padding(.horizontal, 3).background(Capsule().fill(Theme.accent.opacity(0.9))).foregroundStyle(.black)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(2)
                                }
                            }
                            .frame(height: 70)
                            .saturation(on ? 1 : 0.15).opacity(on ? 1 : 0.45)
                            .shadow(color: Color.black.opacity(on ? 0.22 : 0), radius: 6, y: 3)
                            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Color.white, lineWidth: 2.5).opacity(rig.pick.contains(p.slot) ? 1 : 0))
                            .overlay(alignment: .bottomTrailing) {
                                let n = rig.uses(p.slot)
                                if n > 0 {
                                    Text("\(n)").font(.system(size: Theme.fMicro, weight: .bold).monospacedDigit()).padding(.horizontal, 4)
                                        .background(Capsule().fill(Color.white)).foregroundStyle(.black).padding(3)
                                        .help(n == 1 ? "Used by 1 rig check cue" : "Used by \(n) rig check cues")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .onDrag {
                            let slots = rig.pick.contains(p.slot) ? m.palettes.filter { rig.pick.contains($0.slot) }.map(\.slot) : [p.slot]
                            return NSItemProvider(object: RigDrag.payload(slots: slots) as NSString)
                        }
                        .help(m.detail(p))
                        .contextMenu {
                            if picking { Button(on ? "Turn Off" : "Turn On") { if on { turnOff([p]) } else { m.set(p, true) } } }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
        .alert("Turn Off \(pendingOff.count == 1 ? "This Palette" : "These Palettes")?", isPresented: Binding(get: { !pendingOff.isEmpty }, set: { if !$0 { pendingOff = [] } })) {
            Button("Turn Off and Remove Cues", role: .destructive) {
                rig.removeCues(using: Set(pendingOff.map(\.slot)))
                pendingOff.forEach { m.set($0, false) }
                pendingOff = []
            }
            Button("Cancel", role: .cancel) { pendingOff = [] }
        } message: {
            Text("Used by \(pendingCues) rig check cues. Turning them off removes them.")
        }
    }
}

struct ExportPanel: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @EnvironmentObject var macroLib: MacroLibrary
    @State private var includeRig = true
    @State private var exporting = false
    @State private var choice = AppModel.ExportChoice()

    var body: some View {
        VStack(spacing: 0) {
            summary
            Divider().overlay(Theme.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Fold("Fixtures", id: "fixtures", open: true) { fixtures }
                }.padding(12)
            }
            .noTopFade()
        }
        .background(Theme.bg)
    }

    // MARK: header and footer

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(m.selected.count)").font(.system(size: 34, weight: .light).monospacedDigit()).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.6)
            VStack(alignment: .leading, spacing: 0) {
                Text("palettes").font(.system(size: Theme.fBody, weight: .semibold)).lineLimit(1)
                let n = m.collisions.count + m.showClashes.count
                Text(n == 0 ? "selected" : "\(n) number clash\(n == 1 ? "" : "es")")
                    .font(.system(size: Theme.fSmall)).foregroundStyle(n == 0 ? Color.secondary : Color.red)
            }
            Spacer()
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: sections

    private var fixtures: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(m.loaded.enumerated()), id: \.element.id) { i, f in
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.names[i]).font(.callout.bold()).lineLimit(1)
                    Text("\(f.modeName)  ·  Leader \(String(f.leader))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 10) {
                        if let n = m.libPersonality(for: i)?.footprint ?? m.personality(for: i)?.footprint, n > 0 {
                            Text("\(n) DMX Channels").font(.caption).foregroundStyle(.secondary)
                        }
                        if ColourSystems.detect(f.fixture, mode: f.modeName) != nil {
                            let cal = m.calRecord(for: i) != nil
                            if cal {
                                HStack(spacing: 4) {
                                    CIEMark(dark: false).scaleEffect(0.8)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func intField(_ title: LocalizedStringKey, _ value: Binding<Int>) -> some View {
        HStack { Text(title).font(.callout); Spacer(); TextField("", value: value, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80).multilineTextAlignment(.trailing) }
    }
}


// MARK: - global options bar

enum ExportFormat: String, CaseIterable, Identifiable {
    case newShow, byType, perFixture, cmdByType, cmdPerFixture, csv
    var id: String { rawValue }
    /// What importing this file does on the console, in a line.
    var detail: LocalizedStringKey {
        switch self {
        case .newShow: return "Fixture patch, personalities and palettes. Import into a new, empty show only: in a show that already has fixtures it replaces what shares their numbers."
        case .byType: return "One set of palettes for each fixture type. The patch is left alone."
        case .perFixture: return "A separate set of palettes for each fixture. The patch is left alone."
        case .cmdByType: return "One set of palettes for each fixture type, as commands typed into the console."
        case .cmdPerFixture: return "A separate set of palettes for each fixture, as commands typed into the console."
        case .csv: return "A spreadsheet for checking. It is not imported into Eos."
        }
    }
    var title: LocalizedStringKey {
        switch self {
        case .newShow: return "New Show (.asc)"
        case .byType: return "By Type (.asc)"
        case .perFixture: return "Per Fixture (.asc)"
        case .cmdByType: return "By Type (.txt)"
        case .cmdPerFixture: return "Per Fixture (.txt)"
        case .csv: return "Summary Spreadsheet (.csv)"
        }
    }
    /// The question the format answers, used to group the choices.
    static let groups: [(title: LocalizedStringKey, note: LocalizedStringKey, formats: [ExportFormat])] = [
        ("Into A New, Empty Show", "Import with File, Import, USITT ASCII.", [.newShow]),
        ("Into Your Existing Show", "Palettes only. Import with Merge Data on. Needs your Eos show file loaded.", [.byType, .perFixture]),
        ("Typed At The Console", "Nothing is replaced.", [.cmdByType, .cmdPerFixture]),
        ("Not For Eos", "For checking.", [.csv]),
    ]
}

/// Everything that applies to the whole show lives along the bottom; the right-hand panel is for the selected fixtures.
struct GlobalBar: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject var lic = LicenseManager.shared
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject var rig: RigCheckModel
    @EnvironmentObject var macroLib: MacroLibrary
    @State private var includeRig = true
    @State private var exporting = false
    @State private var choice = AppModel.ExportChoice()
    @State private var format = ExportFormat.byType
    @State private var exportStep = 0

    var body: some View {
        VStack(spacing: 0) {
            if let line = messageLine {
                HStack(spacing: 8) {
                    Text(line.text).font(.caption).foregroundStyle(line.color).lineLimit(1)
                    if !m.showClashes.isEmpty { Button("Move Clear") { m.moveClearOfShow() }.controlSize(.small) }
                    Spacer()
                }.padding(.horizontal, 16).padding(.vertical, 5).background(Theme.wash(0.07))
            }
            HStack(alignment: .center, spacing: 14) {
                if LicenseManager.enabled && !lic.isLicensed { Button("Enter License") { openWindow(id: "licence") }.buttonStyle(.plain).foregroundStyle(Theme.accent) }
                Spacer(minLength: 8)
                if LicenseManager.enabled && !lic.isLicensed { Text("Unlicensed").font(.caption).foregroundStyle(.orange).fixedSize() }
                if m.tab != .archive { Button {
                    if m.tab == .rig { m.exportRigCheck(rig) }
                    else if m.tab == .macros { m.exportMacros(macroLib) }
                    else if let r = refPage { m.exportReferences(r.cat, rig: rig) }
                    else { choice = AppModel.ExportChoice(); exportStep = 0; exporting = true }
                } label: { Text(m.tab == .rig ? "Export Rig Check" : m.tab == .macros ? "Export Macros" : refPage.map { "Export \($0.title)" } ?? m.exportTitle).frame(width: 176) }
                    .buttonStyle(EosKeyGrand()).fixedSize()
                    .disabled(m.tab == .rig ? !rig.types.values.contains { $0.steps.contains(where: \.enabled) } : m.tab == .macros ? macroLib.ticked.isEmpty : refPage.map { r in !rig.presets.contains { $0.cat == r.cat } } ?? m.selected.isEmpty) }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(Theme.panel)
        .onReceive(NotificationCenter.default.publisher(for: .startExport)) { _ in
            if m.loaded.isEmpty { m.show(m.library.items) }
            if !m.selected.isEmpty { choice = AppModel.ExportChoice(); exportStep = 0; exporting = true }
        }
        .sheet(isPresented: $exporting) { exportSheet }
    }

    /// The reference pages each export just their own cards.
    private var refPage: (cat: String, title: String)? {
        switch m.tab {
        case .presets: return ("preset", "Presets")
        case .focus: return ("focus", "Focus Palettes")
        case .intensity: return ("intensity", "Intensity Palettes")
        case .colourref: return ("colour", String(localized: "Color Palettes"))
        case .beamref: return ("beam", "Beam Palettes")
        default: return nil
        }
    }

    private func exportPreview(rigOn: Bool) -> some View {
        let ps = m.selected.filter(choice.keeps)
        let colour = ps.filter { $0.type == .color }, beam = ps.filter { $0.type == .beam }
        let lists = (format == .newShow && includeRig) ? m.loaded.compactMap { f in rig.types[f.id].flatMap { $0.steps.contains(where: \.enabled) ? $0 : nil } } : []
        let fixtures = choice.personalities && format == .newShow
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if fixtures {
                    previewSection("Fixtures", count: m.loaded.count) {
                        ForEach(Array(m.loaded.enumerated()), id: \.offset) { i, f in previewRow("\(f.leader)", m.names[i], "") }
                    }
                }
                if !lists.isEmpty {
                    previewSection("Rig Check", count: lists.count) {
                        ForEach(lists, id: \.id) { t in
                            let name = m.loaded.firstIndex { $0.id == t.id }.map { m.names[$0] } ?? t.id
                            previewRow("\(t.list)", name, t.channelList.isEmpty ? "No Channels Entered, Left Out" : "\(t.steps.filter(\.enabled).count) cues")
                        }
                    }
                }
                if !colour.isEmpty {
                    previewSection(String(localized: "Color Palettes"), count: colour.count) { ForEach(colour) { p in previewRow(p.number, p.label, p.group) } }
                }
                if !beam.isEmpty {
                    previewSection("Beam Palettes", count: beam.count) { ForEach(beam) { p in previewRow(p.number, p.label, p.group) } }
                }
            }
        }
    }

    private func previewSection<C: View>(_ title: String, count: Int, @ViewBuilder rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: Theme.fBody, weight: .semibold)).foregroundStyle(Theme.inkDim)
                Spacer()
                Text("\(count)").font(.system(size: Theme.fSmall).monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.horizontal, 2)
            LazyVStack(spacing: 0) { rows() }
                .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.wash(0.04)))
                .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
        }
    }

    private func previewRow(_ number: String, _ label: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Text(number).font(.system(size: Theme.fBody).monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            Text(label).lineLimit(1)
            Spacer()
            Text(detail).font(.system(size: Theme.fBody)).foregroundStyle(.secondary).lineLimit(1)
        }.padding(.horizontal, 12).frame(height: 28)
    }

    private enum ExportStep: String {
        case format = "Format", fixtures = "Fixtures", palettes = "Palettes", rig = "Rig Check", macros = "Macros", review = "Review"
    }

    private func exportSteps() -> [ExportStep] {
        let isNew = format == .newShow
        var out: [ExportStep] = [.format]
        if isNew || (format != .csv && m.loaded.count > 1) { out.append(.fixtures) }
        out.append(.palettes)
        if isNew && rig.types.values.contains(where: { !$0.steps.isEmpty }) { out.append(.rig) }
        if isNew && !macroLib.ticked.isEmpty { out.append(.macros) }
        out.append(.review)
        return out
    }

    private var exportSheet: some View {
        let steps = exportSteps()
        let at = min(exportStep, steps.count - 1)
        let step = steps[at]
        let isNew = format == .newShow
        let rigOn = isNew && includeRig && rig.hasCues
        let lists = rig.types.values.filter { !$0.steps.isEmpty }.count
        let kept = m.selected.filter(choice.keeps)
        let problem: String? = {
            switch format {
            case .newShow: return m.newShowProblems.first
            case .byType: return m.ascProblems(byType: true).first
            case .perFixture: return m.ascProblems(byType: false).first
            default: return nil
            }
        }()
        let last = at == steps.count - 1
        return VStack(alignment: .leading, spacing: 14) {
            Text(m.exportTitle).font(.system(size: 17, weight: .semibold))
            HStack(spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, st in
                    Button { exportStep = i } label: {
                        Text(st.rawValue).font(.system(size: Theme.fSmall, weight: i == at ? .semibold : .regular))
                            .foregroundStyle(i == at ? Color.black : (i < at ? Theme.accent : Theme.inkDim))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(i == at ? Theme.accent : Theme.wash(0.07)))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .padding(10).frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Color.orange.opacity(0.12)))
            }
            if m.loaded.count < m.library.items.count {
                HStack {
                    Text("\(m.loaded.count) of \(m.library.items.count) fixtures selected").font(.callout).foregroundStyle(.orange)
                    Spacer()
                    Button("Include All") { m.show(m.library.items) }.controlSize(.small)
                }
            }
            exportStepBody(step, isNew: isNew, rigOn: rigOn).frame(height: problem == nil ? 380 : 380 - 52 - 14)
            HStack(spacing: 10) {
                Text("\(kept.count) palettes" + (rigOn ? " · \(lists) cue lists" : "")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { exporting = false }.keyboardShortcut(.cancelAction).buttonStyle(EosKey()).fixedSize()
                if at > 0 { Button("Back") { exportStep = at - 1 }.buttonStyle(EosKey()).fixedSize() }
                if last {
                    Button("Export") {
                        exporting = false
                        switch format {
                        case .newShow: m.exportNewShow(rig: rigOn ? rig : nil, macros: choice.macros ? macroLib.ticked : [], choice: choice)
                        case .byType: m.exportASCII(byType: true, choice: choice)
                        case .perFixture: m.exportASCII(byType: false, choice: choice)
                        case .cmdByType: m.exportCommands(byType: true, choice: choice)
                        case .cmdPerFixture: m.exportCommands(byType: false, choice: choice)
                        case .csv: m.exportCSV(choice: choice)
                        }
                    }
                    .buttonStyle(EosKeyPrimary()).frame(width: 120).keyboardShortcut(.defaultAction).disabled(problem != nil)
                } else {
                    Button("Next") { exportStep = at + 1 }.buttonStyle(EosKeyPrimary()).frame(width: 120).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(width: 480)
    }

    private enum Destination: CaseIterable { case newShow, existing, console, sheet }
    private var destination: Destination {
        switch format { case .newShow: return .newShow; case .byType, .perFixture: return .existing; case .cmdByType, .cmdPerFixture: return .console; case .csv: return .sheet }
    }
    private var perFixture: Bool { format == .perFixture || format == .cmdPerFixture }
    private func choose(_ d: Destination, perFixture pf: Bool) {
        switch d {
        case .newShow: format = .newShow
        case .existing: format = pf ? .perFixture : .byType
        case .console: format = pf ? .cmdPerFixture : .cmdByType
        case .sheet: format = .csv
        }
    }

    private var formatPicker: some View {
        let cards: [(Destination, LocalizedStringKey, String, String)] = [
            (.newShow, "New Show", "doc.badge.plus", ".asc"), (.existing, "Existing Show", "arrow.down.doc", ".asc"),
            (.console, "Console Commands", "terminal", ".txt"), (.sheet, "Spreadsheet", "tablecells", ".csv")]
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(cards, id: \.0) { c in
                    let on = destination == c.0
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: c.2).font(.system(size: 20)).foregroundStyle(on ? Theme.accent : Theme.inkDim)
                        Text(c.1).font(.system(size: Theme.fLabel))
                        Text(c.3).font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.wash(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(on ? Theme.accent : Theme.hairline, lineWidth: on ? 1.5 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { choose(c.0, perFixture: perFixture) }
                }
            }
            if destination == .existing || destination == .console {
                Picker("", selection: Binding(get: { perFixture }, set: { choose(destination, perFixture: $0) })) {
                    Text("By Type").tag(false)
                    Text("Per Fixture").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            if destination == .newShow {
                Label("Import into an empty show only", systemImage: "exclamationmark.triangle.fill").font(.system(size: Theme.fSmall)).foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private func exportStepBody(_ step: ExportStep, isNew: Bool, rigOn: Bool) -> some View {
        let colourGroups = exportGroups(.color), beamGroups = exportGroups(.beam)
        let gelCount = m.selected.filter { $0.gelID != nil }.count
        switch step {
        case .format:
            ScrollView {
                formatPicker
            }
        case .fixtures:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isNew { exportSection("Show", rows: [exportRow("Fixture Personalities and Patch", "\(m.loaded.count)", $choice.personalities)]) }
                    if m.loaded.count > 1 {
                        exportSection("Leader Channels", action: ("Renumber", { m.numberByTypeChannels(from: 8001) }), rows: m.loaded.indices.map(leaderRow))
                    }
                }
            }
        case .palettes:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !colourGroups.isEmpty { exportSection(String(localized: "Color"), groups: colourGroups.map(\.name), rows: colourGroups.map(exportGroupRow)) }
                    if !beamGroups.isEmpty { exportSection("Beam", groups: beamGroups.map(\.name), rows: beamGroups.map(exportGroupRow)) }
                    if gelCount > 0 { exportSection("Gels", rows: [exportRow(String(localized: "Gel Colors"), "\(gelCount)", $choice.gels)]) }
                }
            }
        case .rig:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    exportSection("Rig Check", rows: [
                        exportRow("Include Cue Lists", "\(rig.types.values.filter { !$0.steps.isEmpty }.count)", $includeRig),
                        AnyView(Toggle("One Cue List for the Show", isOn: $rig.oneList).padding(.horizontal, 12).frame(height: 32)),
                AnyView(Toggle("Link Each List to the Next", isOn: $rig.linkLists).padding(.horizontal, 12).frame(height: 32)),
                    ])
                    ForEach(m.loaded.indices, id: \.self) { i in
                        if let t = rig.types[m.loaded[i].id], !t.steps.isEmpty { rigTypeCard(i) }
                    }
                }
            }
        case .macros:
            ScrollView {
                exportSection("Macros", rows: [exportRow("Include Ticked Macros", "\(macroLib.ticked.filter { !$0.isDivider }.count)", $choice.macros)])
            }
        case .review:
            VStack(alignment: .leading, spacing: 10) {
                if format == .newShow || format == .byType || format == .perFixture { importWarning(format, rigOn: rigOn) }
                exportPreview(rigOn: rigOn)
            }
        }
    }

    private func importWarning(_ f: ExportFormat, rigOn: Bool) -> some View {
        var boxes = AppModel.importBoxes(m.selected.filter(choice.keeps))
        if f == .newShow {
            if choice.personalities { boxes = ["Fixtures", "Patch"] + boxes }
            if rigOn { boxes.append("Cues") }
            if choice.macros && !macroLib.ticked.isEmpty { boxes.append("Macros") }
        }
        return VStack(alignment: .leading, spacing: 4) {
            Label("Before You Import in Eos", systemImage: "exclamationmark.triangle.fill").font(.system(size: Theme.fBody, weight: .semibold))
            Text(AppModel.importAdvice(boxes) + (f == .newShow ? " Best into a new, empty show: anything sharing a number with this file is replaced." : " Without Merge Data? on, Eos replaces what is already there."))
                .font(.system(size: Theme.fSmall)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.orange).padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Color.orange.opacity(0.12)))
    }

    private func exportGroups(_ t: PaletteType) -> [(name: String, count: Int)] {
        var order: [String] = [], n: [String: Int] = [:]
        for p in m.selected where p.gelID == nil && p.type == t { if n[p.group] == nil { order.append(p.group) }; n[p.group, default: 0] += 1 }
        return order.map { ($0, n[$0]!) }
    }

    private func exportGroupRow(_ g: (name: String, count: Int)) -> AnyView {
        exportRow(g.name, "\(g.count)", Binding(get: { !choice.skipGroups.contains(g.name) },
            set: { if $0 { choice.skipGroups.remove(g.name) } else { choice.skipGroups.insert(g.name) } }))
    }

    private func exportRow(_ title: String, _ count: String, _ on: Binding<Bool>) -> AnyView {
        AnyView(
            HStack(spacing: 10) {
                Image(systemName: on.wrappedValue ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on.wrappedValue ? Theme.accent : Color.secondary)
                Text(title)
                Spacer()
                Text(count).font(.system(size: Theme.fBody).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
            .onTapGesture { on.wrappedValue.toggle() }
        )
    }

    /// Channels, list and first cue for one fixture type's rig check list, with its two timing options.
    private func rigTypeCard(_ i: Int) -> some View {
        let id = m.loaded[i].id
        func bind<T>(_ kp: WritableKeyPath<RigType, T>, _ fallback: T) -> Binding<T> {
            Binding(get: { rig.types[id]?[keyPath: kp] ?? fallback }, set: { rig.types[id]?[keyPath: kp] = $0 })
        }
        let clash = m.leaders.filter { $0 == m.loaded[i].leader }.count > 1
        return exportSection(m.names[i], rows: [
            AnyView(HStack { Text("By Type"); Spacer(); TextField("", value: Binding(get: { m.loaded[i].leader }, set: { m.loaded[i].leader = $0 }), format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80).multilineTextAlignment(.trailing)
                .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(clash ? Color.red : Color.clear, lineWidth: 1.5)) }
                .padding(.horizontal, 12).frame(height: 36)),
            AnyView(HStack { Text("Channels"); Spacer(); TextField("1-50, 61", text: bind(\.channels, "")).textFieldStyle(.roundedBorder).frame(width: 150).multilineTextAlignment(.trailing)
                .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke((rig.types[id]?.channelList.isEmpty ?? true) ? Color.red : Color.clear, lineWidth: 1.5)) }
                .padding(.horizontal, 12).frame(height: 36)),
            AnyView(HStack { Text("Cue List"); Spacer(); TextField("", value: bind(\.list, 101), format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80).multilineTextAlignment(.trailing)
                Text("First Cue").padding(.leading, 12); TextField("", value: bind(\.firstCue, 1), format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80).multilineTextAlignment(.trailing) }
                .padding(.horizontal, 12).frame(height: 36)),
            AnyView(Toggle("Auto Intensity", isOn: bind(\.startsFull, true)).padding(.horizontal, 12).frame(height: 32)),
            AnyView(Toggle("Release At End", isOn: bind(\.releases, false)).padding(.horizontal, 12).frame(height: 32)),
            AnyView(HStack { Text("Cue Link"); Spacer()
                Picker("", selection: bind(\.linkMode, .follow)) { ForEach(LinkMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 220) }
                .padding(.horizontal, 12).frame(height: 32)),
        ])
    }

    private func leaderRow(_ i: Int) -> AnyView {
        let clash = m.leaders.filter { $0 == m.loaded[i].leader }.count > 1
        return AnyView(
            HStack(spacing: 10) {
                Text(m.names[i]).lineLimit(1)
                Spacer()
                TextField("", value: Binding(get: { m.loaded[i].leader }, set: { m.loaded[i].leader = $0 }), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 80)
                    .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(clash ? Color.red : Color.clear, lineWidth: 1.5))
            }
            .padding(.horizontal, 12).frame(height: 36)
        )
    }

    private func exportSection(_ title: String, groups: [String] = [], action: (String, () -> Void)? = nil, rows: [AnyView]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(title).font(.system(size: Theme.fBody, weight: .semibold)).foregroundStyle(Theme.inkDim)
                Spacer()
                if let action { Button(action.0, action: action.1).buttonStyle(.plain).foregroundStyle(.secondary) }
                if groups.count > 1 {
                    Button("All") { groups.forEach { choice.skipGroups.remove($0) } }.buttonStyle(.plain).foregroundStyle(.secondary)
                    Button("None") { groups.forEach { choice.skipGroups.insert($0) } }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.font(.system(size: Theme.fSmall)).padding(.horizontal, 2)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    rows[i]
                    if i < rows.count - 1 { Divider().overlay(Theme.hairline) }
                }
            }
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.wash(0.04)))
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
        }
    }

    private var messageLine: (text: String, color: Color)? {
        if let p = m.newShowProblems.first { return (p, .orange) }
        if !m.showClashes.isEmpty { return ("\(m.showClashes.count) palette numbers are already used in your show.", .red) }
        if !m.status.isEmpty, m.statusIsError { return (m.status, .red) }   // confirmations like "Saved" no longer show; failures still do
        return nil
    }
}

// MARK: - gels

struct GelView: View {
    @EnvironmentObject var m: AppModel
    @State private var search = ""
    @State private var brands: Set<String> = []   // empty means all
    @State private var anchor: String?

    private func click(_ gel: Gel) {
        let on = m.gelSelection.contains(gel.id)
        if Platform.shiftDown, let a = anchor,
           let i = shown.firstIndex(where: { $0.id == a }), let j = shown.firstIndex(where: { $0.id == gel.id }) {
            let ids = shown[min(i, j)...max(i, j)].map(\.id)
            if m.gelSelection.contains(a) { m.gelSelection.formUnion(ids) } else { m.gelSelection.subtract(ids) }
        } else if on { m.gelSelection.remove(gel.id) } else { m.gelSelection.insert(gel.id) }
        anchor = gel.id
    }

    private var shown: [Gel] {
        GelCatalog.all.filter { g in
            (brands.isEmpty || brands.contains(g.brand)) &&
            (search.isEmpty || g.title.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if !m.hasCMY {
                    Label("No Loaded Fixture Mode Has CMY or RGBW Color Mixing, So No Gel Palettes", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else {
                }
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Number or name, e.g. 106 or red", text: $search).textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: 320)
                    .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
                    Spacer()
                    Button("Select Shown (\(shown.count))") { m.gelSelection.formUnion(shown.map(\.id)) }
                    Button("Deselect Shown") { m.gelSelection.subtract(shown.map(\.id)) }
                        .disabled(!shown.contains { m.gelSelection.contains($0.id) })
                    Button("Clear All") { m.gelSelection.removeAll() }.disabled(m.gelSelection.isEmpty)
                }
                HStack(spacing: 4) {
                    FilterKey(title: "All", on: brands.isEmpty) { brands = [] }
                    ForEach(GelCatalog.brands, id: \.self) { b in
                        FilterKey(title: b, on: brands.contains(b)) {
                            if Platform.shiftDown || Platform.commandDown {
                                if brands.contains(b) { brands.remove(b) } else { brands.insert(b) }
                            } else { brands = [b] }
                        }
                    }
                }
            }.padding(16)
            Divider().overlay(Theme.hairline)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 5, alignment: .top)], alignment: .leading, spacing: 5) {
                    ForEach(shown) { gel in tile(gel) }
                }.padding(16)
            }
        }
        .background(Theme.bg)
    }

    @ViewBuilder private func tile(_ gel: Gel) -> some View {
        let on = m.gelSelection.contains(gel.id)
        let pal = on ? m.gelPalettes.first { $0.label == gel.title } : nil
        Button {
            click(gel)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.tile : Theme.tileOff)
                VStack(spacing: 1) {
                    Text(gel.id).font(.system(size: Theme.fSmall, weight: .semibold))
                    Text(gel.name).font(.system(size: Theme.fMicro)).lineLimit(2).multilineTextAlignment(.center).foregroundStyle(Theme.inkDim)
                    Spacer(minLength: 0)
                }.padding(.horizontal, 4).padding(.top, 5)
                Triangle().fill(Color(red: gel.r, green: gel.g, blue: gel.b)).frame(width: 24, height: 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                if let n = m.gelNumber(gel) {
                    Text(n).font(.system(size: Theme.fCaption, weight: .semibold).monospacedDigit())
                        .foregroundStyle(on ? Theme.accent : Theme.inkDim)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.horizontal, 4).padding(.bottom, 2)
                }
                if pal?.approx == true {
                    Text("≈").font(.system(size: Theme.fBody, weight: .bold)).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(3)
                }
            }
            .frame(height: 62)
            .opacity(on ? 1 : 0.6)
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(on ? Theme.accent : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!m.hasCMY)
        .help(pal.map { m.detail($0) } ?? "\(gel.brand) \(gel.title): \(Int(gel.Y))% transmission")
    }
}

// MARK: - preview

struct PreviewView: View {
    var body: some View { PaletteGrid() }
}


// MARK: - Eos compatibility

struct CompatBox: View {
    @EnvironmentObject var m: AppModel
    @Binding var pickingShow: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let show = m.eosShow {
                HStack {
                    Image(systemName: "doc.text").foregroundStyle(.secondary)
                    Text(m.eosShowFile).font(.callout).lineLimit(1)
                    Spacer()
                    Button("Change") { pickingShow = true }.controlSize(.small)
                    Button("Remove") { m.clearShow() }.controlSize(.small)
                }
                ForEach(m.loaded.indices, id: \.self) { i in fixtureRow(i, show) }
            } else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: "doc.text.magnifyingglass").font(.system(size: 30)).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Check Fixtures Against Your Show").font(.system(size: Theme.fTitle, weight: .semibold))
                                Text("Choose the ASCII export of your Eos show to see whether each fixture's personality matches the patch.").foregroundStyle(Theme.inkDim).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button("Choose Eos ASCII") { pickingShow = true }.frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder private func fixtureRow(_ i: Int, _ show: EosShow) -> some View {
        let rep = m.report(for: i)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon(rep)).foregroundStyle(color(rep))
                Text(m.names[i]).font(.callout.bold()).lineLimit(1)
            }
            Picker("Personality", selection: Binding<Int?>(get: { i < m.loaded.count ? m.loaded[i].eosPersonality : nil }, set: { if i < m.loaded.count { m.loaded[i].eosPersonality = $0 } })) {
                Text("Best Match" + (m.loaded[i].eosPersonality == nil ? (rep.map { ": \($0.personality.title)" } ?? ": none found") : "")).tag(Int?.none)
                Divider()
                ForEach(show.personalities.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { p in
                    Text(p.title + (p.patchedCount > 0 ? "  (patched ×\(p.patchedCount))" : "")).tag(Int?.some(p.id))
                }
            }
            if let rep {
                Text(rep.safe ? "No Problems" : "Palettes May Not Land Correctly")
                    .font(.caption).foregroundStyle(rep.safe ? Color.green : Color.red)
                ForEach(rep.issues) { issue in
                    Label(issue.text, systemImage: issue.level == .error ? "xmark.octagon.fill" : (issue.level == .warning ? "exclamationmark.triangle.fill" : "info.circle"))
                        .font(.caption)
                        .foregroundStyle(issue.level == .error ? Color.red : (issue.level == .warning ? Color.orange : Color.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("No Matching Personality")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func icon(_ r: CompatReport?) -> String {
        guard let r else { return "questionmark.circle.fill" }
        return r.safe ? (r.worst == .warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill") : "xmark.octagon.fill"
    }
    private func color(_ r: CompatReport?) -> Color {
        guard let r else { return .orange }
        return r.safe ? (r.worst == .warning ? .orange : .green) : .red
    }
}


// MARK: - Eos colour calibration

struct CalBox: View {
    @EnvironmentObject var m: AppModel
    @Binding var pickingLibrary: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let cal = m.calibration {
                HStack {
                    Image(systemName: "paintpalette").foregroundStyle(.secondary)
                    Text("\(cal.records.count) records from \(cal.sourceName)").font(.callout).lineLimit(2)
                    Spacer()
                    Button("Settings") { openAppSettings() }.controlSize(.small)
                }
                ForEach(m.loaded.indices, id: \.self) { i in row(i) }
            } else {
                Button("Load Eos Library") { openAppSettings() }
            }
        }
    }

    @ViewBuilder private func row(_ i: Int) -> some View {
        let rec = m.calRecord(for: i)
        let hasColour = m.calCandidates(for: i).isEmpty == false || m.loaded[i].calChoice != nil
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: rec != nil ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(rec != nil ? Color.green : Color.secondary)
                Text(m.names[i]).font(.callout.bold()).lineLimit(1)
            }
            if hasColour {
                Picker("Color Data", selection: Binding<String?>(get: { i < m.loaded.count ? m.loaded[i].calChoice : nil }, set: { if i < m.loaded.count { m.loaded[i].calChoice = $0 } })) {
                    Text("Automatic: " + (m.loaded[i].calChoice == nil ? (rec?.name ?? "GDTF data") : "…")).tag(String?.none)
                    Text("GDTF Data Only").tag(String?.some("gdtf"))
                    Divider()
                    ForEach(m.calCandidates(for: i)) { r in Text(r.name).tag(String?.some(r.id)) }
                }
                if m.loaded[i].calChoice != nil, m.loaded[i].calChoice != "gdtf", let r = rec {
                    Text("Stand-In: \(r.name)")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else if rec == nil {
                    Text("GDTF Color Data")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("No Gel Matching").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}


/// The fixture palettes one kind at a time: Colour or Beam, then one group (Colour wheel, Zoom, Frost, Shutters ...) per page,
/// like the console's own palette pages.
struct FixturePalettes: View {
    @EnvironmentObject var m: AppModel
    var only: Int? = nil      // show just this fixture type's palettes (Rig Check)
    var fixedType: PaletteType? = nil   // Rig Check shows Colour and Beam on their own pages
    @State private var type: PaletteType = .color
    @State private var group: String?
    @State private var cat = "All"
    @State private var chipHeight: CGFloat = 56
    private static let gelKey = "\u{1}gels"

    init(only: Int? = nil, fixedType: PaletteType? = nil) {
        self.only = only; self.fixedType = fixedType
        _type = State(initialValue: fixedType ?? .color)
    }

    @State private var fixtureFilter: Set<Int> = []   // Whole Show: empty means every fixture
    private var scope: Set<Int>? { only.map { [$0] } ?? (fixtureFilter.isEmpty ? nil : fixtureFilter) }
    private func mine(_ p: Palette) -> Bool { scope.map { s in p.values.contains { s.contains($0.fixture) } } ?? true }
    private var ofType: [(name: String, palettes: [Palette])] {
        m.groups.filter { $0.palettes.first?.type == type }
            .map { (name: $0.name, palettes: $0.palettes.filter(mine)) }.filter { !$0.palettes.isEmpty }
    }
    /// Eos's own beam categories: Form (zoom, iris, edge, frost, strobe, effects), Image (gobos, animation) and Shutter (framing).
    private static func category(_ n: String) -> String {
        let l = n.lowercased()
        if l.contains("frame") || l.contains("shutter rotation") || l == "shutters" || l.contains("framing") { return "Shutter" }
        if l.contains("strobe") { return "Form" }
        if l.contains("gobo") || l.contains("animation") { return "Image" }
        if l.contains("zoom") || l.contains("iris") || l.contains("frost") || l.contains("focus") || l.contains("edge") || l.contains("diffus")
            || l.contains("prism") || l.contains("effect") || l.contains("fx") { return "Form" }
        return "Other"
    }
    private var categories: [String] {
        let real = ["Form", "Image", "Shutter", "Other"].filter { c in ofType.contains { Self.category($0.name) == c } }
        return real.count < 2 ? [] : ["All", "In Use"] + real
    }
    /// Groups with something switched on come first; empty ones follow, each keeping its own order.
    private func populatedFirst(_ list: [(name: String, palettes: [Palette])]) -> [(name: String, palettes: [Palette])] {
        list.filter { g in g.palettes.contains { m.isOn($0) } } + list.filter { g in !g.palettes.contains { m.isOn($0) } }
    }
    private var shown: [(name: String, palettes: [Palette])] {
        switch categories.contains(cat) ? cat : "All" {
        case "All": return populatedFirst(ofType)
        case "In Use": return ofType.filter { g in g.palettes.contains { m.isOn($0) } }
        default: return populatedFirst(ofType.filter { Self.category($0.name) == cat })
        }
    }
    private var current: (name: String, palettes: [Palette])? { shown.first { $0.name == group } ?? shown.first }
    private func count(_ t: PaletteType) -> Int { m.palettes.filter { $0.type == t && m.isOn($0) && mine($0) }.count }

    var body: some View {
        VStack(spacing: 0) {
            if only == nil && m.loaded.count > 1 {
                HStack(spacing: 4) {
                    FilterKey(title: "All Fixtures", on: fixtureFilter.isEmpty, double: { fixtureFilter = []; group = nil; m.setGroup(m.palettes.filter { $0.type == type }, true) }) { fixtureFilter = [] }
                    ForEach(m.loaded.indices, id: \.self) { i in
                        FilterKey(title: m.names[i], on: fixtureFilter.contains(i), double: {
                            fixtureFilter = [i]; group = nil
                            m.setGroup(m.palettes.filter { $0.type == type && $0.values.contains { $0.fixture == i } }, true)
                        }) {
                            if Platform.shiftDown || Platform.commandDown {
                                if fixtureFilter.contains(i) { fixtureFilter.remove(i) } else { fixtureFilter.insert(i) }
                            } else { fixtureFilter = [i] }
                            group = nil; settle()
                        }
                    }
                    Spacer()
                }.padding(.horizontal, 16).padding(.top, 10)
            }
            if only != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(populatedFirst(ofType), id: \.name) { g in
                            let on = g.palettes.filter { m.isOn($0) }.count
                            ParamKey(title: g.name, sub: "\(on)/\(g.palettes.count)", on: group != Self.gelKey && current?.name == g.name, dim: on == 0,
                                     double: { group = g.name; m.setGroup(g.palettes, true) }) { group = g.name }.frame(width: 138)
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 8)
                }.noTopFade().frame(height: 66)
            } else {
            VStack(alignment: .leading, spacing: 8) {
                if !categories.isEmpty { HStack(spacing: 4) {
                    ForEach(categories, id: \.self) { c in
                        ParamKey(title: c, sub: nil, on: cat == c, small: true) { cat = c }.frame(width: 96)
                    }
                    Spacer(minLength: 0)
                } }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 4)], spacing: 4) {
                        ForEach(shown, id: \.name) { g in
                            let on = g.palettes.filter { m.isOn($0) }.count
                            ParamKey(title: g.name, sub: "\(on)/\(g.palettes.count)", on: group != Self.gelKey && current?.name == g.name, dim: on == 0,
                                     double: { group = g.name; m.setGroup(g.palettes, true) }) { group = g.name }
                        }
                        if fixedType == nil && type == .color && (cat == "All") {
                            ParamKey(title: String(localized: "Gel Colors"), sub: m.gelSelection.isEmpty ? nil : "\(m.gelSelection.count)", on: group == Self.gelKey) { group = Self.gelKey }
                        }
                    }.padding(.trailing, 2)
                    .background(GeometryReader { Color.clear.preference(key: ChipHeightKey.self, value: $0.size.height) })
                }.noTopFade().frame(height: min(chipHeight, 172))
                .onPreferenceChange(ChipHeightKey.self) { chipHeight = $0 }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            }
            Divider().overlay(Theme.hairline)
            if group == Self.gelKey && fixedType == nil { GelView() } else {
            ScrollView {
                if let g = current {
                    GroupCard(name: g.name, palettes: g.palettes, flat: true, showTypeCount: scope == nil || scope!.count > 1, picking: only != nil).padding(16)
                } else {
                    Text("No \(type == .color ? "color" : "beam") palettes for this fixture.").foregroundStyle(.secondary).padding(40)
                }
            }
            }
        }
        .onAppear { if fixedType == nil { type = m.paletteType }; settle() }
        .onChange(of: m.paletteType) { t in if fixedType == nil { type = t } }
        .onChange(of: m.palettes.count) { _ in settle() }
        .onChange(of: only) { _ in group = nil; settle() }
        .onChange(of: m.loaded.count) { _ in fixtureFilter = []; group = nil }
        .onChange(of: type) { _ in group = nil; cat = "All" }
    }

    private func settle() {
        if fixedType == nil, ofType.isEmpty, group != Self.gelKey { type = type == .color ? .beam : .color; group = nil; m.paletteType = type }
    }

    private func typeKey(_ title: LocalizedStringKey, _ t: PaletteType) -> some View {
        let on = type == t
        return Button { type = t; group = nil } label: {
            VStack(spacing: 0) {
                Text(title).font(.system(size: Theme.fBody, weight: .semibold))
                Text("\(count(t))").font(.system(size: Theme.fCaption)).foregroundStyle(.secondary)
            }
            .foregroundStyle(on ? Theme.accent : Theme.inkDim)
            .frame(width: 64, height: 40)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? (t == .beam ? Theme.navy : Theme.raised) : Theme.well))
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(on ? Theme.accent.opacity(0.8) : Color.clear))
        }.buttonStyle(.plain)
    }
}


struct PropsID: Identifiable { var id: String }

/// Right-click > Properties…: everything specific to one fixture type in one place.
struct FixtureProperties: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var wizard = false
    @State private var pers: LibPersonality?
    @State private var cands: [CalRecord] = []

    private var i: Int? { m.loaded.firstIndex(where: { $0.id == id }) }

    /// The personality and colour records are worked out once when the sheet opens and again when the choice changes, not on every redraw.
    private func refresh() {
        guard let i else { return }
        let t0 = Date(); defer { Perf.log.notice("Properties refresh \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        pers = m.libPersonality(for: i) ?? m.gdtfPersonality(for: i)
        cands = m.calCandidates(for: i)
    }

    private func field<C: View>(_ label: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: Theme.fSmall, weight: .semibold)).foregroundStyle(Theme.inkDim)
            content()
        }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: Theme.crTiny).fill(Theme.well))
            .overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(Theme.hairline))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let i {
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.loaded[i].item.displayName).font(.system(size: 20, weight: .bold))
                    if m.loaded[i].item.eosID == nil {
                        Text(m.loaded[i].item.fileName).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }.padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 16)
                Divider().overlay(Theme.hairline)
                HStack(alignment: .top, spacing: 0) {
                    settings(i).frame(width: 320).padding(24)
                    Divider().overlay(Theme.hairline)
                    if let pers { dmxLayout(pers).padding(24) }
                    else { Spacer() }
                }
                Divider().overlay(Theme.hairline)
                HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(EosKeyPrimary()) }
                    .padding(.horizontal, 24).padding(.vertical, 14)
            } else {
                Text("This fixture isn't loaded.").padding(24)
            }
        }
        .frame(width: 880, height: 640)
        .onAppear { Perf.log.notice("Properties appear"); refresh() }
        .onChange(of: i.map { m.loaded[$0].libChoice }) { _ in refresh() }
        .onChange(of: i.map { m.loaded[$0].modeName }) { _ in refresh() }
        .onChange(of: wizard) { _ in refresh() }
        .sheet(isPresented: $wizard) {
            if let i, let start = pers { PersonalityWizard(index: i, start: start).environmentObject(m) }
        }
    }

    private func settings(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Name on Console") {
                box { TextField("", text: Binding(get: { m.loaded.indices.contains(i) ? (m.loaded[i].alias ?? "") : "" },
                                                  set: { if m.loaded.indices.contains(i) { m.loaded[i].alias = $0.isEmpty ? nil : $0 } }),
                                prompt: Text(m.loaded[i].item.name)) }
            }
            field("Mode") {
                Picker("", selection: Binding(get: { m.loaded.indices.contains(i) ? m.loaded[i].modeName : "" },
                                              set: { if m.loaded.indices.contains(i) { m.loaded[i].modeName = $0 } })) {
                    ForEach(m.loaded[i].fixture.modes.map(\.name), id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
            }
            field("Type Leader Channel") {
                HStack(spacing: 10) {
                    box { TextField("", value: Binding(get: { m.loaded.indices.contains(i) ? m.loaded[i].leader : 0 },
                                                       set: { if m.loaded.indices.contains(i) { m.loaded[i].leader = $0 } }),
                                    format: .number.grouping(.never)) }.frame(width: 110)
                    if m.loaded.indices.contains(i), m.loaded.filter({ $0.leader == m.loaded[i].leader }).count > 1 {
                        Text("Used by Another Fixture").font(.caption).foregroundStyle(.red)
                    }
                }
            }
            if !m.channelClashes(i, rig: rig).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(m.channelClashes(i, rig: rig), id: \.self) { c in Label(c, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.red).font(.system(size: Theme.fBody)) }
                }
            }
            field("Channels") {
                HStack(spacing: 10) {
                    box { TextField("1-50, 61", text: Binding(get: { rig.types[id]?.channels ?? "" },
                                                              set: { rig.ensure(id, index: i, in: m); rig.types[id]?.channels = $0 })) }.frame(width: 260)
                    if let n = rig.types[id]?.channelList.count, n > 0 { Text("\(n) Units").font(.caption).foregroundStyle(Theme.inkDim) }
                }
            }
            field("Eos Personality") {
                Picker("", selection: Binding<String?>(get: { m.loaded.indices.contains(i) ? m.loaded[i].libChoice : nil },
                                                       set: { if m.loaded.indices.contains(i) { m.loaded[i].libChoice = $0 } })) {
                    Text("Automatic: " + (m.libEntry(for: i)?.title ?? "No Match")).tag(String?.none)
                    Divider()
                    Text("Build from the GDTF").tag(String?.some("gdtf"))
                    ForEach(m.libCandidates(for: i)) { e in
                        if calibrated(e) { Label { Text(e.title) } icon: { Image(platformImage: CIEMark.menuImage) }.tag(String?.some(e.id)) }
                        else { Text(e.title).tag(String?.some(e.id)) }
                    }
                }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
            }
            field("Color Data") {
                Picker("", selection: Binding<String?>(get: { m.loaded.indices.contains(i) ? m.loaded[i].calChoice : nil },
                                                       set: { if m.loaded.indices.contains(i) { m.loaded[i].calChoice = $0 } })) {
                    Text("Automatic").tag(String?.none)
                    Text("GDTF Data Only").tag(String?.some("gdtf"))
                    ForEach(cands) { r in Text(r.name).tag(String?.some(r.id)) }
                }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
            }
            field("Color Match") {
                let can = m.loaded.indices.contains(i) && m.canMatchSpectrally(i)
                Picker("", selection: Binding<String>(get: { can && m.loaded.indices.contains(i) ? (m.loaded[i].matchMode ?? "brightest") : "brightest" },
                                                      set: { if m.loaded.indices.contains(i) { m.loaded[i].matchMode = $0 == "brightest" ? nil : $0 } })) {
                    ForEach(ColourMatch.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading).disabled(!can)
            }
            if m.loaded[i].custom != nil {
                HStack {
                    Text("A Custom Personality Is in Use").font(.caption).foregroundStyle(.orange)
                    Button("Revert to Library") { m.loaded[i].custom = nil }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private static let paramNames: [Int: String] = [
        1: "Intensity", 2: "Pan", 3: "Tilt", 9: "Cyan", 10: "Magenta", 11: "Yellow", 59: "CTB", 61: "CTO", 73: "Iris", 76: "Frost",
        78: "Focus", 79: "Zoom", 199: "Color Wheel", 200: "Gobo Wheel 1", 219: "Gobo Wheel 2", 204: "Shutter", 206: "Gobo 1 Index / Rotate",
        211: "Frame Angle A", 212: "Frame Thrust A", 213: "Frame Angle B", 214: "Frame Thrust B", 215: "Frame Angle C", 216: "Frame Thrust C",
        217: "Frame Angle D", 218: "Frame Thrust D", 220: "Frame Assembly", 1719: "CTC", 10562: "Tint",
    ]

    private func dmxLayout(_ p: LibPersonality) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("DMX Layout").font(.system(size: Theme.fTitle, weight: .semibold))
                Spacer()
                Text("\(p.footprint) Channels").font(.system(size: Theme.fBody)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("DMX").frame(width: 64, alignment: .leading)
                    Text("Parameter")
                    Spacer()
                    Text("Ranges").frame(width: 64, alignment: .trailing)
                    Text("Size").frame(width: 52, alignment: .trailing)
                }
                .font(.system(size: Theme.fSmall, weight: .semibold)).foregroundStyle(Theme.inkDim)
                .padding(.horizontal, 12).frame(height: 28).background(Theme.raised)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(p.channels.enumerated()), id: \.offset) { n, c in
                            HStack(spacing: 12) {
                                Text(c.offsets.count > 1 ? "\(c.offsets.min()!)–\(c.offsets.max()!)" : "\(c.offsets.first ?? 0)")
                                    .font(.system(size: Theme.fBody, weight: .medium).monospacedDigit()).foregroundStyle(Theme.accent).frame(width: 64, alignment: .leading)
                                Text(EosShowNames.table[c.param] ?? EosParameterNames.table[c.param] ?? Self.paramNames[c.param] ?? "Parameter \(c.param)").font(.system(size: Theme.fBody))
                                Spacer()
                                Text(c.slots.count > 1 && c.param != 1 ? "\(c.slots.count)" : "").font(.system(size: Theme.fBody).monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                                Text(c.offsets.count > 1 ? "16 Bit" : "8 Bit").font(.system(size: Theme.fSmall)).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                            }
                            .padding(.horizontal, 12).frame(height: 26)
                            .background(n % 2 == 0 ? Color.clear : Theme.wash(0.03))
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .background(Theme.well)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cr))
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
        }
    }
}

/// Reference points for the rig check: a preset number and a name. The app sets no pan, tilt or position; you record the
/// preset on the console and the cue simply recalls it.
struct PresetsView: View {
    @Environment(\.undoManager) private var undo
    enum Mode { case presets, focus, intensity, colour, beam, both }
    var mode: Mode = .both
    var allowsAdd = true      // off inside Rig Check: cards are only added from their own sidebar pages
    @EnvironmentObject var rig: RigCheckModel
    @EnvironmentObject var m: AppModel
    @State private var count = 12
    @State private var fromArchive: ArchiveKind?

    private struct Kind {
        var cat: String, title: String, blurb: String, tint: Color, word: String
    }
    private static let kinds: [Kind] = [
        Kind(cat: "preset", title: "Preset Reference Points", blurb: "", tint: Theme.tone(0.30, 0.12, 0.40), word: "Preset"),
        Kind(cat: "focus", title: "Focus Palettes", blurb: "", tint: Theme.tone(0.08, 0.30, 0.32), word: "Focus"),
        Kind(cat: "intensity", title: "Intensity Palettes", blurb: "", tint: Theme.tone(0.36, 0.27, 0.05), word: "Intensity"),
        Kind(cat: "colour", title: String(localized: "Color Palettes"), blurb: "", tint: Theme.tone(0.35, 0.10, 0.25), word: String(localized: "Color")),
        Kind(cat: "beam", title: "Beam Palettes", blurb: "", tint: Theme.tone(0.05, 0.15, 0.40), word: "Beam"),
    ]

    private func inCat(_ p: RigPreset, _ cat: String) -> Bool { p.cat == cat }

    private func make(_ label: String, _ cat: String, first: Int? = nil) {
        let mine = rig.presets.filter { inCat($0, cat) }
        var n = first ?? ((mine.map(\.number).max() ?? 0) + 1)
        let used = Set(mine.map(\.number))
        while used.contains(n) { n += 1 }
        var p = RigPreset(number: n, label: label)
        if cat == "focus" { p.focus = true } else if cat != "preset" { p.group = cat }
        rig.presets.append(p)
    }

    private func generate(_ cat: String) {
        undo?.remember("Generate Presets", on: rig, was: rig.presets, now: { rig.presets }, apply: { rig.presets = $0 })
        rig.presets.removeAll { inCat($0, cat) }
        if cat == "focus" {
            for i in 1...count { var p = RigPreset(number: i, label: "STAGE \(i)"); p.focus = true; rig.presets.append(p) }
        } else {   // intensity: Out, then even steps up to Full
            let steps = max(count, 2)
            for i in 0..<steps {
                let level = Int((Double(i) / Double(steps - 1) * 100).rounded())
                var p = RigPreset(number: i + 1, label: level == 0 ? "OUT" : level == 100 ? "FULL" : "\(level)%"); p.group = "intensity"
                rig.presets.append(p)
            }
        }
    }

    private struct Field: Hashable { var id: UUID; var second: Bool }
    @FocusState private var focus: Field?

    private var shownKinds: [Kind] {
        switch mode {
        case .presets: return [Self.kinds[0]]
        case .focus: return [Self.kinds[1]]
        case .intensity: return [Self.kinds[2]]
        case .colour: return [Self.kinds[3]]
        case .beam: return [Self.kinds[4]]
        case .both: return Self.kinds
        }
    }

    /// Tab goes number, name, then the next tile's number; shift-tab goes back.
    private func tab(_ from: Field, back: Bool) -> KeyPress.Result {
        let ids = shownKinds.flatMap { k in rig.presets.filter { inCat($0, k.cat) }.map(\.id) }
        guard let i = ids.firstIndex(of: from.id), !ids.isEmpty else { return .ignored }
        if !back { focus = from.second ? Field(id: ids[(i + 1) % ids.count], second: false) : Field(id: from.id, second: true) }
        else { focus = from.second ? Field(id: from.id, second: false) : Field(id: ids[(i + ids.count - 1) % ids.count], second: true) }
        return .handled
    }

    private func card(_ p: Binding<RigPreset>, _ k: Kind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                Text(k.word).font(.caption).foregroundStyle(.secondary)
                TextField("", value: p.number, format: .number.grouping(.never)).frame(width: 50)
                    .focused($focus, equals: Field(id: p.wrappedValue.id, second: false))
                    .onKeyPress(.tab, phases: .down) { press in tab(Field(id: p.wrappedValue.id, second: false), back: press.modifiers.contains(.shift)) }
                Spacer()
                Button { undo?.remember("Delete \(k.word)", on: rig, was: rig.presets, now: { rig.presets }, apply: { rig.presets = $0 }); rig.presets.removeAll { $0.id == p.wrappedValue.id } } label: { Image(systemName: "xmark.circle").accessibilityLabel("Delete \(k.word)") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            TextField("Name", text: p.label)
                .focused($focus, equals: Field(id: p.wrappedValue.id, second: true))
                .onKeyPress(.tab, phases: .down) { press in tab(Field(id: p.wrappedValue.id, second: true), back: press.modifiers.contains(.shift)) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.crTiny).fill(k.tint))
        .overlay(RoundedRectangle(cornerRadius: Theme.crTiny).stroke(Theme.wash(0.12)))
        .onDrag { NSItemProvider(object: RigDrag.payload(preset: p.wrappedValue) as NSString) }
    }

    private func section(_ k: Kind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if mode == .both { Text(k.title).font(.system(size: Theme.fLabel, weight: .semibold)) }
                if allowsAdd { Button { make(k.word.uppercased(), k.cat) } label: { Label("Add \(k.word)\(k.cat == "preset" ? "" : " Palette")", systemImage: "plus") } }
                Spacer()
                if allowsAdd, let ak = ArchiveKind.allCases.first(where: { RigPreset.cat(of: $0) == k.cat && $0 != .macro && $0 != .cue }) {
                    Button { fromArchive = ak } label: { Label("Add From Archive", systemImage: "archivebox") }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach($rig.presets) { $p in if inCat(p, k.cat) { card($p, k) } }
            }
        }
    }

    var body: some View {
        let shown = shownKinds
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(shown, id: \.cat) { k in
                    section(k)
                    if mode == .both && k.cat != "beam" { Divider() }
                }
            }.padding(16)
        }
        .onAppear { if mode == .intensity { count = 5 } else if mode == .focus { count = 12 } }
        .sheet(item: $fromArchive) { k in
            CopyToShowWizard(pickFrom: k) { _ in }.environmentObject(m)
        }
    }
}


/// Browser for the Eos fixture library, laid out like the console's own patch browser: manufacturer tree on the left,
/// the selected personality's parameters on the right.
struct EosLibraryPicker: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var reloading = false
    @State private var open: Set<Int> = []
    @State private var picked: LibEntry?
    @State private var curRow: Row?
    @State private var rowList: [R] = []
    @State private var info: (footprint: Int, colour: String, calibrated: Bool?)?
    @State private var openModels: Set<String> = []
    @State private var openedInSearch: Set<Row> = []   // groups the user has opened while a search is running; every group starts closed
    private final class InfoCache { var d: [String: (footprint: Int, colour: String, calibrated: Bool?)] = [:] }
    @State private var infoCache = InfoCache()
    @State private var haystack: [String] = []
    @State private var byMaker: [(id: Int, name: String, idx: [Int])] = []
    @State private var params: [ParamRow] = []

    struct ParamRow: Identifiable { let id = UUID(); var dmx: String; var name: String; var category: String; var range: String }

    private let sel = Theme.accent

    private func makerName(_ id: Int) -> String { m.manufacturers[id] ?? "Manufacturer \(id)" }

    private var words: [String] { search.lowercased().split(separator: " ").map(String.init) }

    /// Manufacturer groups after the search filter. A search opens every group that has a match.
    private var groups: [(id: Int, name: String, entries: [LibEntry])] {
        let w = words
        return byMaker.compactMap { g in
            let es = g.idx.filter { i in w.allSatisfy { haystack[i].contains($0) } }.map { m.fixtureIndex[$0] }
            return es.isEmpty ? nil : (g.id, g.name, es.sorted { ($0.model, $0.mode) < ($1.model, $1.mode) })
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search the Fixture Library", text: $search).textFieldStyle(.plain).font(.system(size: Theme.fTitle))
                    .onKeyPress(phases: [.down, .repeat]) { press in (press.key == .upArrow || press.key == .downArrow || (press.key == .leftArrow || press.key == .rightArrow)) ? key(press.key) : .ignored }
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.square").accessibilityLabel("Clear Search") }.buttonStyle(.plain).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9).background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well)).overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.accent.opacity(0.8), lineWidth: 1)).padding(10)
            if !m.fixtureIndex.isEmpty && m.manufacturers.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                    Text(m.calBusy ? "Reading the Library…" : "This Library Was Loaded Without Manufacturer Names").foregroundStyle(Color.orange)
                    Spacer()
                    if m.calBusy { ProgressView().controlSize(.small) }
                    else { Button("Reload Library") { reloading = true } }
                }
                .font(.system(size: Theme.fBody)).padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Color.orange.opacity(0.12))).padding(.horizontal, 10)
            }
            if m.fixtureIndex.isEmpty {
                Spacer()
                Text("Load the Eos Fixture Library in Settings to Add Fixtures").foregroundStyle(.secondary)
                Button("Open Settings") { openAppSettings() }
                Spacer()
            } else {
                HStack(spacing: 0) {
                    tree.frame(width: 360)
                    Rectangle().fill(Theme.raised).frame(width: 1)
                    table
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add to Show") { if let p = picked { add(p) } }.buttonStyle(EosKeyPrimary()).disabled(picked == nil).keyboardShortcut(.defaultAction)
            }.padding(10).background(Theme.well)
        }
        .frame(width: 900, height: 560).background(Theme.bg).appearance()
        .onAppear { build() }
        .fileImporter(isPresented: $reloading, allowedContentTypes: [.zip]) { r in if case .success(let u) = r { m.importCalibration(url: u) } }
        .onChange(of: m.manufacturers.count) { _ in build() }
        .onChange(of: picked) { e in params = e.map(rows) ?? []; info = e.map(summary) }
        .onChange(of: search) { _ in openedInSearch = []; openModels = []; rowList = buildRows() }
        .onChange(of: openedInSearch) { _ in rowList = buildRows() }
        .onChange(of: open) { _ in rowList = buildRows() }
        .onChange(of: openModels) { _ in rowList = buildRows() }
    }

    // MARK: tree

    private enum Row: Hashable { case maker(Int), model(String), entry(String) }

    private struct R {
        var row: Row; var parent: Row?; var entry: LibEntry?
        var title: String; var count: Int?; var indent: CGFloat; var expanded: Bool
    }

    private static let modeWords: Set<String> = ["basic", "standard", "std", "extended", "ext", "ludicrous", "compact", "full", "reduced", "mini", "min", "max", "normal",
        "advanced", "enhanced", "pro", "cld", "wrm", "rgb", "rgbw", "rgba", "rgbl", "cmy", "mono", "simple", "hires", "hi-res", "lite", "light", "expert", "default", "vector", "tracking", "mode"]
    private static func isModeWord(_ w: String) -> Bool {
        let l = w.lowercased()
        return modeWords.contains(l) || l.range(of: #"^\d+(ch|bit|b|-bit|-ch)?$"#, options: .regularExpression) != nil
    }

    /// Splits "MAC Encore Two Extended MC" into the fixture ("MAC Encore Two") and its mode ("Extended MC") when the name ends in a mode word.
    private static func split(_ e: LibEntry) -> (base: String, mode: String)? {
        var w = e.title.split(separator: " ").map(String.init)
        let mc = w.last?.lowercased() == "mc"
        if mc { w.removeLast() }
        guard w.count >= 2, isModeWord(w.last!) else { return nil }
        return (w.dropLast().joined(separator: " "), w.last! + (mc ? " MC" : ""))
    }

    /// What is on screen, top to bottom: manufacturers, fixtures with several modes, and individual entries.
    private func buildRows() -> [R] {
        var out: [R] = []
        let searching = !words.isEmpty
        for g in groups {
            let mk = Row.maker(g.id)
            let mOpen = searching ? openedInSearch.contains(mk) : open.contains(g.id)
            out.append(R(row: mk, parent: nil, entry: nil, title: g.name, count: g.entries.count, indent: 8, expanded: mOpen))
            guard mOpen else { continue }
            let list = Array(g.entries.prefix(600))
            func base(_ e: LibEntry) -> String { e.model.replacingOccurrences(of: "_", with: " ") }
            func mode(_ e: LibEntry) -> String { e.mode.isEmpty ? e.title : e.mode.replacingOccurrences(of: "_", with: " ") }
            var byBase: [String: [LibEntry]] = [:]
            for e in list { byBase[base(e).lowercased(), default: []].append(e) }
            var done = Set<String>()
            for e in list {
                let key = base(e).lowercased()
                let mine = byBase[key]!
                if mine.count >= 2 && !e.mode.isEmpty {
                    guard done.insert(key).inserted else { continue }
                    let id = "\(g.id)|\(key)"
                    let fOpen = openModels.contains(id)
                    out.append(R(row: .model(id), parent: mk, entry: nil, title: base(e), count: mine.count, indent: 24, expanded: fOpen))
                    if fOpen { for x in mine { out.append(R(row: .entry(x.id), parent: .model(id), entry: x, title: mode(x), count: nil, indent: 44, expanded: false)) } }
                } else {
                    out.append(R(row: .entry(e.id), parent: mk, entry: e, title: e.title, count: nil, indent: 28, expanded: false))
                }
            }
        }
        return out
    }

    private var current: Row? { picked.map { .entry($0.id) } ?? curRow }

    private func select(_ r: R) {
        picked = r.entry
        curRow = r.entry == nil ? r.row : nil
    }

    private func toggle(_ r: R) {
        if !words.isEmpty {
            if case .entry = r.row { return }
            if case .model(let id) = r.row { if openModels.contains(id) { openModels.remove(id) } else { openModels.insert(id) }; return }
            if openedInSearch.contains(r.row) { openedInSearch.remove(r.row) } else { openedInSearch.insert(r.row) }
            return
        }
        switch r.row {
        case .maker(let id): if open.contains(id) { open.remove(id) } else { open.insert(id) }
        case .model(let id): if openModels.contains(id) { openModels.remove(id) } else { openModels.insert(id) }
        case .entry: break
        }
    }

    private func key(_ k: KeyEquivalent) -> KeyPress.Result {
        let rs = rowList
        guard !rs.isEmpty else { return .ignored }
        let i = current.flatMap { c in rs.firstIndex(where: { $0.row == c }) }
        switch k {
        case .downArrow: select(rs[min((i ?? -1) + 1, rs.count - 1)]); return .handled
        case .upArrow: select(rs[max((i ?? 1) - 1, 0)]); return .handled
        case .leftArrow:
            guard let i else { return .handled }
            if rs[i].entry == nil, rs[i].expanded { toggle(rs[i]) }
            else if let p = rs[i].parent, let pi = rs.firstIndex(where: { $0.row == p }) { select(rs[pi]) }
            return .handled
        case .rightArrow:
            guard let i else { return .handled }
            if rs[i].entry == nil {
                if rs[i].expanded { if i + 1 < rs.count, rs[i + 1].parent == rs[i].row { select(rs[i + 1]) } }
                else { toggle(rs[i]) }
            }
            return .handled
        default: return .ignored
        }
    }

    private var tree: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rowList, id: \.row) { r in
                        let on = r.entry == nil ? (picked == nil && curRow == r.row) : picked?.id == r.entry!.id
                        HStack(spacing: 6) {
                            if r.entry == nil { Image(systemName: r.expanded ? "chevron.down" : "chevron.right").font(.system(size: Theme.fMicro)).frame(width: 12) }
                            Text(r.title).font(.system(size: Theme.fLabel)).lineLimit(1)
                            Spacer()
                            if let e = r.entry {
                                let s = rowInfo(e)
                                HStack(spacing: 6) {
                                    Text(s.footprint > 0 ? "\(s.footprint)" : "").font(.system(size: Theme.fSmall).monospacedDigit()).foregroundStyle(on ? Color.black.opacity(0.6) : .secondary).frame(width: 28, alignment: .trailing)
                                    Group { if s.calibrated == true { CIEMark(dark: on) } else { Color.clear } }.frame(width: 15, height: 15)
                                }
                            }
                            if let c = r.count { Text("\(c)").font(.system(size: Theme.fSmall)).foregroundStyle(on ? Color.black.opacity(0.6) : .secondary) }
                        }
                        .padding(.leading, r.indent).padding(.trailing, 8).padding(.vertical, r.entry == nil ? 4 : 3)
                        .foregroundStyle(on ? Theme.onAccent : Theme.ink)
                        .background(on ? sel : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if let e = r.entry { add(e) } else { toggle(r) } }
                        .onTapGesture { select(r); if r.entry == nil { toggle(r) } }
                        .id(r.row)
                    }
                    if rowList.isEmpty { Text("No matches.").foregroundStyle(.secondary).padding(14) }
                }
            }
            .onChange(of: picked) { e in if let e { proxy.scrollTo(Row.entry(e.id)) } }
            .onChange(of: curRow) { r in if let r { proxy.scrollTo(r) } }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in key(press.key) }
    }

    // MARK: parameter table

    /// DMX footprint and whether the Eos calibration data has a record for this personality.
    private func rowInfo(_ e: LibEntry) -> (footprint: Int, colour: String, calibrated: Bool?) {
        if let hit = infoCache.d[e.id] { return hit }
        let s = summary(e)
        infoCache.d[e.id] = s
        return s
    }

    private func summary(_ e: LibEntry) -> (footprint: Int, colour: String, calibrated: Bool?) {
        guard let p = EosFixtureLibrary.personality(e) else { return (0, "", nil) }
        let hasColour = p.channels.contains { [1719, 9, 10, 11, 12, 13, 14, 48, 51, 52, 53, 199, 61, 59].contains($0.param) }
        guard hasColour else { return (p.footprint, "No color parameters", nil) }
        if (p.spectrum ?? 0) > 0 {   // the library carries measured colour data for this personality
                        return (p.footprint, "ETC Calibrated", true)
        }
        if let cal = m.calibration, CalibrationMatch.byName(cal, name: e.title, dcid: e.id) != nil { return (p.footprint, "ETC Calibrated", true) }
        return (p.footprint, "Not ETC Calibrated", false)
    }

    private var table: some View {
        VStack(spacing: 0) {
            if picked != nil, let sm = info {
                HStack(spacing: 14) {
                    Text("\(sm.footprint) DMX channels")
                    HStack(spacing: 5) {
                        if sm.calibrated == true { CIEMark(dark: false); Text(sm.colour) }
                    }
                    Spacer()
                }.font(.system(size: Theme.fBody)).padding(.horizontal, 10).padding(.vertical, 6)
                Divider().overlay(Theme.hairline)
            }
            HStack {
                Text("DMX").frame(width: 60, alignment: .leading)
                Text("Name").frame(width: 170, alignment: .leading)
                Text("Category").frame(width: 100, alignment: .leading)
                Text("User Range").frame(maxWidth: .infinity, alignment: .leading)
            }.font(.system(size: Theme.fSmall)).foregroundStyle(Theme.accent).padding(.horizontal, 10).padding(.vertical, 5)
            Divider().overlay(Theme.hairline)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(params) { r in
                        HStack {
                            Text(r.dmx).frame(width: 60, alignment: .leading)
                            Text(r.name).frame(width: 170, alignment: .leading)
                            Text(r.category).frame(width: 100, alignment: .leading)
                            Text(r.range).frame(maxWidth: .infinity, alignment: .leading)
                        }.font(.system(size: Theme.fBody)).padding(.horizontal, 10).padding(.vertical, 3)
                        Divider().overlay(Theme.raised)
                    }
                }
            }
            .overlay { if picked == nil { Text("Select a Fixture").foregroundStyle(.secondary) } }
        }
    }

    private func rows(_ e: LibEntry) -> [ParamRow] {
        guard let p = EosFixtureLibrary.personality(e) else { return [] }
        return p.channels.sorted { ($0.offsets.min() ?? 0) < ($1.offsets.min() ?? 0) }.map { c in
            let (name, cat) = Self.info(c.param)
            let dmx = c.offsets.map(String.init).joined(separator: ", ")
            var range = "*"
            if c.slots.count == 1, let s = c.slots.first { range = "\(String(format: "%g", s.lo)) > \(String(format: "%g", s.hi))" }
            else if c.slots.isEmpty { range = "" }
            return ParamRow(dmx: dmx, name: name, category: cat, range: range)
        }
    }

    private static let names: [Int: (String, String)] = [
        1: ("Intens", "Intensity"), 2: ("Pan", "Position"), 3: ("Tilt", "Position"), 9: ("Cyan", "Color"), 10: ("Magenta", "Color"), 11: ("Yellow", "Color"),
        12: ("Red", "Color"), 13: ("Green", "Color"), 14: ("Blue", "Color"), 48: ("Amber", "Color"), 50: ("Indigo", "Color"), 51: ("White", "Color"),
        52: ("Cool White", "Color"), 53: ("Warm White", "Color"), 59: ("CTB", "Color"), 61: ("CTO", "Color"), 73: ("Iris", "Form"), 76: ("Diffusion", "Form"),
        78: ("Edge", "Form"), 79: ("Zoom", "Form"), 199: ("Color Select", "Color"), 200: ("Gobo Select", "Image"), 201: ("Beam Fx Select", "Form"),
        204: ("Shutter Strobe", "Form"), 206: ("Gobo Index/Speed", "Image"), 211: ("Frame Angle A", "Shutter"), 212: ("Frame Thrust A", "Shutter"),
        213: ("Frame Angle B", "Shutter"), 214: ("Frame Thrust B", "Shutter"), 215: ("Frame Angle C", "Shutter"), 216: ("Frame Thrust C", "Shutter"),
        217: ("Frame Angle D", "Shutter"), 218: ("Frame Thrust D", "Shutter"), 219: ("Gobo Select 2", "Image"), 220: ("Frame Assembly", "Shutter"),
        221: ("Gobo Index/Speed 2", "Image"), 1719: ("Color Temperature", "Color"), 4091: ("UV", "Color"), 10562: ("Tint", "Color"),
        20675: ("Lime", "Color"), 63255: ("Deep Red", "Color"),
    ]
    private static func info(_ id: Int) -> (String, String) {
        if let n = names[id] { return n }
        let n = EosShowNames.table[id] ?? EosParameterNames.table[id]
        return (n ?? "Parameter \(id)", "")
    }

    private func build() {
        haystack = m.fixtureIndex.map { (makerName($0.mfr) + " " + $0.model + " " + $0.mode).replacingOccurrences(of: "_", with: " ").lowercased() }
        var by: [Int: [Int]] = [:]
        for (i, e) in m.fixtureIndex.enumerated() { by[e.mfr, default: []].append(i) }
        byMaker = by.map { ($0.key, makerName($0.key), $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        rowList = buildRows()
    }

    private func add(_ e: LibEntry) {
        let item = m.library.addEos(e)
        let isNew = !m.loaded.contains(where: { $0.id == item.id })
        m.show(m.loaded.map(\.item) + (isNew ? [item] : []))
        if isNew { m.offerChannels([item.id]) }
        dismiss()
    }
}

/// The show's name in the title bar: double-click to rename.
struct ShowName: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject var save: SaveState
    var body: some View { Text(m.projectName + (save.unsaved ? "*" : "")) }
}

struct ShowTitle: View {
    @EnvironmentObject var m: AppModel
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if m.startOpen { EmptyView() } else if editing {
                TextField("Name This Show", text: $draft)
                    .textFieldStyle(.plain).font(.headline).multilineTextAlignment(.center)
                    .frame(width: 240).padding(.vertical, 3).focused($focused).focusEffectDisabled()
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.accent).frame(height: 1.5) }
                    .onSubmit { commit() }
                    .onExitKey { editing = false }
                    .onChange(of: focused) { f in if !f && editing { commit() } }
                    .padding(.horizontal, 8)
            } else {
                ShowName(save: m.saveState).font(.system(size: Theme.fLabel, weight: .semibold)).foregroundStyle(Theme.inkDim).lineLimit(1)
                    .frame(minWidth: 180).padding(.horizontal, 16).padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { draft = m.projectName; editing = true; focused = true }
            }
        }
    }

    private func commit() {
        let n = draft.trimmingCharacters(in: .whitespaces)
        m.customName = n.isEmpty || n == "Untitled Show" ? nil : n
        editing = false
    }
}


/// The CIE 1931 horseshoe, shown only on fixtures that have ETC calibration data.
struct CIEHorseshoe: Shape {
    func path(in r: CGRect) -> Path {
        let pts: [(Double, Double)] = [(0.1741, 0.0050), (0.1440, 0.0297), (0.0913, 0.1327), (0.0454, 0.2950), (0.0082, 0.5384), (0.0139, 0.7502),
                                       (0.0743, 0.8338), (0.2296, 0.7543), (0.3731, 0.6245), (0.5125, 0.4866), (0.6270, 0.3725), (0.6915, 0.3083), (0.7347, 0.2653)]
        var p = Path()
        for (i, v) in pts.enumerated() {
            let pt = CGPoint(x: r.minX + v.0 / 0.75 * r.width, y: r.maxY - v.1 / 0.85 * r.height)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

extension AppModel {
    func isCalibrated(_ e: LibEntry) -> Bool {
        if let hit = CalCache.d[e.id] { return hit }
        var r = false
        guard let p = EosFixtureLibrary.personality(e) else { return false }
        if (p.spectrum ?? 0) > 0 { r = true }
        else if let cal = calibration, CalibrationMatch.byName(cal, name: e.title, dcid: e.id) != nil { r = true }
        CalCache.d[e.id] = r
        return r
    }
}
extension FixtureProperties { func calibrated(_ e: LibEntry) -> Bool { m.isCalibrated(e) } }
enum CalCache { static var d: [String: Bool] = [:] }

struct CIEMark: View {
    static let menuImage: PlatformImage = {
        let r = ImageRenderer(content: CIEMark(dark: false).frame(width: 15, height: 15))
        r.scale = 2
        #if canImport(AppKit)
        let img = r.nsImage ?? NSImage()
        img.isTemplate = false
        return img
        #else
        return r.uiImage ?? UIImage()
        #endif
    }()
    var dark: Bool
    var body: some View {
        ZStack {
            CIEHorseshoe().fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: UnitPoint(x: 0.33, y: 0.4)))
            CIEHorseshoe().stroke(dark ? Color.black.opacity(0.6) : Theme.wash(0.7), lineWidth: 0.7)
        }
        .frame(width: 15, height: 15)
    }
}


private struct ChipHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}


struct ExportReceiptView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    let receipt: ExportReceipt

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                Text("Export Saved").font(.system(size: 17, weight: .semibold))
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Text(receipt.url.lastPathComponent).font(.system(size: Theme.fLabel, weight: .semibold))
                    Text(receipt.url.deletingLastPathComponent().path(percentEncoded: false)).font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim).lineLimit(2)
                    if !receipt.counts.isEmpty {
                        Divider()
                        ForEach(receipt.counts, id: \.label) { c in
                            HStack { Text(LocalizedStringKey(c.label)); Spacer(); Text("\(c.n)").monospacedDigit() }.font(.system(size: Theme.fBody))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if receipt.isASCII {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Load It On The Console").font(.system(size: Theme.fLabel, weight: .semibold))
                    Text("1. Copy The File To A USB Drive Or The Console's Shared Folder")
                    Text("2. In Eos Choose File, Import, USITT ASCII, As Library Fixtures")
                    Text("3. Turn Merge Data On, Then Tick " + (receipt.boxes.isEmpty ? String(localized: "What The File Holds") : receipt.boxes.joined(separator: ", ")))
                }.font(.system(size: Theme.fBody)).foregroundStyle(Theme.inkDim)
            }
            HStack {
                Button("Show In Finder") { Reveal.show(receipt.url) }.buttonStyle(EosKey())
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(EosKeyPrimary()).fixedSize().keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 460)
    }
}

enum Reveal {
    static func show(_ url: URL) {
        #if canImport(AppKit)
        NSWorkspace.shared.activateFileViewerSelecting([url])
        #endif
    }
}
