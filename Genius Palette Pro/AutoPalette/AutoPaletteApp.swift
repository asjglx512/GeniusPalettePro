import SwiftUI

@main
struct AutoPaletteApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var rig = RigCheckModel()
    @StateObject private var macroLib = MacroLibrary()

    init() {
        AppLanguage.applyDefault()
        // A saved split-view height from a bigger window makes the next launch draw its content taller than the window, cut off top and bottom.
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("NSSplitView Subview Frames") { UserDefaults.standard.removeObject(forKey: k) }
    }

    var body: some Scene {
        WindowGroup("Genius Palette Pro") {
            ContentView()
                .environmentObject(model).environmentObject(rig).environmentObject(macroLib)
                .appearance()
                .tint(Theme.accent)
                .groupBoxStyle(EosCard())
                .buttonStyle(EosKey())
                .background(Theme.bg)
                #if canImport(AppKit)
                .frame(minWidth: model.startOpen ? 0 : 1100, minHeight: model.startOpen ? 0 : 560)
                .background(WindowSizer(startOpen: model.startOpen))
                #endif
        }
        .defaultSize(width: 1620, height: 945)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutMenuItem() }
            CommandGroup(after: .appInfo) { if LicenseManager.available { LicenceMenuItem() } }
            CommandMenu("Go") {
                Button("Fixtures") { model.tab = .fixture }.keyboardShortcut("1")
                Button("Rig Check") { if model.loaded.count != model.library.items.count { model.show(model.library.items) }; model.tab = .rig }.keyboardShortcut("2")
                Button("Macros") { model.tab = .macros }.keyboardShortcut("3")
                Button("Archive") { model.tab = .archive }.keyboardShortcut("4")
                Divider()
                Button("Presets") { model.tab = .presets }.keyboardShortcut("5")
                Button("Focus Palettes") { model.tab = .focus }.keyboardShortcut("6")
                Button("Intensity Palettes") { model.tab = .intensity }.keyboardShortcut("7")
                Button("Color Palettes") { model.tab = .colourref }.keyboardShortcut("8")
                Button("Beam Palettes") { model.tab = .beamref }.keyboardShortcut("9")
                Divider()
                Button("Search Everything") { NotificationCenter.default.post(name: .quickOpen, object: nil) }.keyboardShortcut("k")
                Button("Search Fixtures") { NotificationCenter.default.post(name: .focusSearch, object: nil) }.keyboardShortcut("f")
            }
            #if canImport(AppKit)
            CommandGroup(replacing: .help) {
                Button("Genius Palette Pro Support") { if let u = URL(string: "https://www.geniuspalette.app/support.html") { NSWorkspace.shared.open(u) } }
                Button("Send Feedback") { Feedback.compose() }
                KeyboardShortcutsMenuItem()
                Divider()
                Button("Privacy Policy") { if let u = URL(string: "https://www.geniuspalette.app/privacy.html") { NSWorkspace.shared.open(u) } }
                WhatsNewMenuItem()
                Button("Setup Guide") { NotificationCenter.default.post(name: .showSetup, object: nil) }
            }
            #endif
            CommandGroup(replacing: .newItem) {
                Button("New Show") { model.requestNewShow() }.keyboardShortcut("n")
                Button("Open Show") { model.openProject() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Save Show") { model.saveProject() }.keyboardShortcut("s")
                Button("Save Show As") { model.saveProjectAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Duplicate Show") { model.duplicateShow() }.disabled(model.projectURL == nil)
                Menu("Revert To Backup") {
                    ForEach(model.backupList, id: \.self) { b in Button(AppModel.backupStamp(b)) { model.restore(backup: b) } }
                }.disabled(model.backupList.isEmpty)
                Button("Start Window") { model.startOpen = true }
                Divider()
                Button("Add Fixtures") { model.showEosPicker = true }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Import GDTF") { NotificationCenter.default.post(name: .openGDTF, object: nil) }
                    .keyboardShortcut("o")
            }
        }
        #if canImport(AppKit)
        Window("What's New", id: "whatsnew") { WhatsNewView().appearance().background(Theme.bg) }
            .windowResizability(.contentSize)
        Window("Keyboard Shortcuts", id: "shortcuts") { ShortcutsView().appearance() }
            .windowResizability(.contentSize)
        Window("About Genius Palette Pro", id: "about") { AboutView().appearance().background(Theme.bg) }
            .windowResizability(.contentSize)
        Window("Rig Check Cue List", id: "cuelist") {
            RigCueListView().environmentObject(model).environmentObject(rig)
                .tint(Theme.accent)
        }
        .defaultSize(width: 1000, height: 680)
        Window("License", id: "licence") { LicenseView().appearance().background(Theme.bg).buttonStyle(EosKey()) }
            .windowResizability(.contentSize)
        #else
        WindowGroup("About Genius Palette Pro", id: "about") { AboutView().appearance().background(Theme.bg) }
        WindowGroup("Rig Check Cue List", id: "cuelist") {
            RigCueListView().environmentObject(model).environmentObject(rig)
                .tint(Theme.accent)
        }
        WindowGroup("License", id: "licence") { LicenseView().appearance().background(Theme.bg).buttonStyle(EosKey()) }
        #endif
        #if canImport(AppKit)
        Settings { SettingsView().environmentObject(model) }
        #endif
    }
}

extension Notification.Name { static let openGDTF = Notification.Name("openGDTF") }


struct AboutMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("About Genius Palette Pro") { openWindow(id: "about") } }
}

struct LicenceMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("Enter License") { openWindow(id: "licence") } }
}

#if canImport(AppKit)
struct KeyboardShortcutsMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("Keyboard Shortcuts") { openWindow(id: "shortcuts") } }
}

struct WhatsNewMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("What's New") { openWindow(id: "whatsnew") } }
}
#endif
