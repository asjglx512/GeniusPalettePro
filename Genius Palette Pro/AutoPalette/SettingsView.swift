import SwiftUI
import UniformTypeIdentifiers

func openAppSettings() {
    #if canImport(AppKit)
    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    #else
    NotificationCenter.default.post(name: .showSettings, object: nil)
    #endif
}
extension Notification.Name { static let showSettings = Notification.Name("showSettings") }

/// App-wide settings (⌘,). The Eos fixture library lives here: one zip from ETC feeds both the fixture personalities
/// and the colour calibration, and is replaced whenever ETC publishes a new one.
struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @State private var picking = false

    private var version: String? {
        guard let n = m.libraryName else { return nil }
        let v = n.replacingOccurrences(of: ".zip", with: "").split(separator: "_").last.map(String.init)
        return v
    }

    @State private var pickingShow = false
    @AppStorage("gdtfShareUnlocked") private var unlockedShare = false
    @State private var tab = "General"
    private var tabs: [(name: String, icon: String)] {
        [("General", "gearshape"), ("Appearance", "circle.lefthalf.filled"), ("Eos Library", "books.vertical"), ("Palette Steps", "slider.horizontal.3"),
         ("Gel Numbers", "number"), ("Eos Show File", "doc.text"), ("Templates", "square.stack"), ("Console (OSC)", "network")]
            + (unlockedShare ? [("GDTF Share", "square.and.arrow.down")] : [])
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(tabs, id: \.name) { t in
                    let on = tab == t.name
                    Button { tab = t.name } label: {
                        HStack(spacing: 9) {
                            Image(systemName: t.icon).frame(width: 18)
                            Text(t.name).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: Theme.fLabel, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.onAccent : Theme.inkDim)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(on ? Theme.accent : Color.clear))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(12).frame(width: Platform.settingsSidebarWidth).frame(maxHeight: .infinity)
            .background(Theme.wash(0.04))
            Divider().overlay(Theme.hairline)
            VStack(alignment: .leading, spacing: 14) {
                Text(tab).font(.title2.weight(.semibold))
                Group {
                    switch tab {
                    case "Eos Library": library
                    case "Palette Steps": paletteSteps
                    case "GDTF Share": GDTFShareView(c: m.share, store: m.gdtfStore)
                    case "Gel Numbers": gelNumbers
                    case "Eos Show File": showFile
                    case "Console (OSC)": console
                    case "Appearance": appearanceTab
                    case "General": generalTab
                    default: templates
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .settingsFrame()
        .background(Theme.bg)
        .appearance().tint(Theme.accent).groupBoxStyle(EosCard()).buttonStyle(EosKey())
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { r in
            if case .success(let url) = r { m.importCalibration(url: url) }
        }
        .fileImporter(isPresented: $pickingShow, allowedContentTypes: [UTType(filenameExtension: "asc") ?? .plainText, .plainText] + ["esf3d", "esf2", "esf"].compactMap { UTType(filenameExtension: $0) }) { r in
            if case .success(let url) = r { m.loadShow(url: url) }
        }
    }

    @AppStorage("autosave") private var autosave = true
    @AppStorage("uiMode") private var uiMode = "standard"
    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Mode") {
                Picker("", selection: $uiMode) {
                    Text("Standard").tag("standard")
                    Text("Workflow").tag("workflow")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
            savingBox
        }
    }

    private var savingBox: some View {
        GroupBox("Saving") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Autosave", isOn: $autosave).toggleStyle(.switch)
                Text(autosave ? "The show file is saved as you work." : "The show file is saved only when you press Save. Unsaved changes show a * after the show name.")
                    .foregroundStyle(Theme.inkDim).font(.callout).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @AppStorage("appearance") private var appearanceChoice = AppearanceChoice.system.rawValue
    private var appearanceTab: some View {
        HStack(spacing: 16) {
            ForEach(AppearanceChoice.allCases, id: \.rawValue) { c in
                let on = appearanceChoice == c.rawValue
                Button { appearanceChoice = c.rawValue } label: {
                    VStack(spacing: 8) {
                        appearanceSwatch(c)
                            .frame(width: 150).frame(height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.crCard))
                            .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(on ? Theme.accent : Theme.hairline, lineWidth: on ? 2.5 : 1))
                        Text(c.rawValue).font(.system(size: Theme.fBody, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.ink : Theme.inkDim)
                    }
                }.buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private func pane(_ dark: Bool) -> some View {
            let bg = dark ? Color(hex: 0x14161C) : Color(hex: 0xF5F5F7)
            let card = dark ? Color(hex: 0x23262F) : Color.white
            return ZStack(alignment: .topLeading) {
                bg
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(Color(hex: 0xF5A524)).frame(width: 34, height: 8)
                    RoundedRectangle(cornerRadius: Theme.crSmall).fill(card).frame(height: 44)
                    HStack(spacing: 4) { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.crTiny).fill(card).frame(height: 14) } }
                }.padding(10)
            }
    }

    @ViewBuilder private func appearanceSwatch(_ c: AppearanceChoice) -> some View {
        switch c {
        case .light: pane(false)
        case .dark: pane(true)
        case .system: HStack(spacing: 0) { pane(false); pane(true) }
        }
    }

    static let stepKeys = ["Zoom", "Iris", "Frost", "Focus", "CTO", "CTB", "CTC", "Tint", "Rotation", "Shutter Box", "Shutter Rotation", "Strobe", "Other Sweeps"]

    private func stepCount(_ pct: Double) -> Int { pct <= 0 ? 0 : Int((100 / pct).rounded()) + 1 }

    /// One parameter: a menu showing "Default (10%)" until changed, the number of palettes it makes, and a way back to the default.
    private func stepRow(_ key: String) -> some View {
        let override = m.steps[key]
        let value = override ?? m.step
        return HStack(spacing: 8) {
            Text(key).font(.system(size: Theme.fBody)).lineLimit(1)
            Spacer(minLength: 6)
            Text(value == 0 ? "No Palettes" : "\(stepCount(value)) Steps").font(.system(size: Theme.fSmall)).foregroundStyle(Theme.inkDim).lineLimit(1)
            Menu {
                Button("Default (\(Int(m.step))%)") { m.steps[key] = nil }
                Divider()
                Button("Off") { m.steps[key] = 0 }
                ForEach([5.0, 10, 20, 25], id: \.self) { o in Button("\(Int(o))%") { m.steps[key] = o } }
            } label: {
                Text(override == nil ? "Default" : override == 0 ? "Off" : "\(Int(value))%")
                    .font(.system(size: Theme.fSmall, weight: override == nil ? .regular : .semibold))
                    .foregroundStyle(override == nil ? Theme.inkDim : Theme.onAccent)
                    .frame(width: 64).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(override == nil ? Theme.wash(0.06) : Theme.accent))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Button { m.steps[key] = nil } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: Theme.fCaption)).accessibilityLabel("Reset to Default") }
                .buttonStyle(.plain).foregroundStyle(Theme.inkDim).help("Reset to Default")
                .opacity(override == nil ? 0 : 1).disabled(override == nil)
        }
    }

    private func stepGroup(_ title: LocalizedStringKey, _ keys: [String]) -> some View {
        GroupBox(title) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                ForEach(keys, id: \.self) { k in stepRow(k) }
            }
        }
    }

    private var paletteSteps: some View {
        let extra = (["Other Sweeps"] + m.sweepNames).filter { !["Strobe", "Rotation"].contains($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    GroupBox("Starting Numbers") {
                        VStack(spacing: 8) { intField("Color Palettes From", $m.colorStart); intField("Beam Palettes From", $m.beamStart) }
                    }.frame(maxWidth: .infinity)
                    GroupBox("All Parameters") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Default Step").font(.callout)
                                Spacer()
                                Picker("", selection: $m.step) { ForEach([5.0, 10, 20, 25], id: \.self) { Text("\(Int($0))%").tag($0) } }
                                    .pickerStyle(.segmented).labelsHidden().frame(width: 190)
                            }
                            HStack {
                                Text("\(stepCount(m.step)) Steps Per Parameter").font(.caption).foregroundStyle(Theme.inkDim)
                                Spacer()
                                Button("Reset All Steps") { m.steps = [:] }.controlSize(.small).disabled(m.steps.isEmpty)
                            }
                        }
                    }.frame(maxWidth: .infinity)
                }
                stepGroup("Beam", ["Zoom", "Iris", "Frost", "Focus"])
                stepGroup("Color", ["CTO", "CTB", "CTC", "Tint"])
                stepGroup("Shutter and Motion", ["Shutter Box", "Shutter Rotation", "Strobe", "Rotation"])
                stepGroup("Other", Array(NSOrderedSet(array: extra)) as? [String] ?? extra)
                GroupBox("Shutter Box") { HStack {
                    Text("Rotate Box Size").font(.callout)
                    Spacer()
                    Picker("", selection: $m.boxRotate) { ForEach([25.0, 50, 75, 100], id: \.self) { Text("\(Int($0))%").tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                } }
            }
        }
    }

    private func intField(_ title: LocalizedStringKey, _ value: Binding<Int>) -> some View {
        HStack { Text(title).font(.callout); Spacer(); TextField("", value: value, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80).multilineTextAlignment(.trailing) }
    }

    private func gelField(_ name: String, _ fraction: Int, _ value: Binding<Int>) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.callout)
            Text(".\(fraction)").font(.callout).foregroundStyle(Theme.inkDim)
            Spacer(minLength: 8)
            TextField("", value: value, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 64).multilineTextAlignment(.trailing)
        }
    }

    private var gelNumbers: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Numbering") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Use the Gel's Own Number", isOn: $m.gelNumbering.enabled)
                        if m.gelNumbering.enabled { Toggle("Lone Gels Take the Whole Number", isOn: $m.gelNumbering.loneWhole) }
                    }
                }
                if m.gelNumbering.enabled {
                    GroupBox("Makers") {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                            gelField("Lee", m.gelNumbering.lee, $m.gelNumbering.lee)
                            gelField("Rosco", m.gelNumbering.rosco, $m.gelNumbering.rosco)
                            gelField("Gam", m.gelNumbering.gam, $m.gelNumbering.gam)
                            gelField("Rosco e-colour+", m.gelNumbering.ecolour, $m.gelNumbering.ecolour)
                        }
                    }
                }
                GroupBox("Other Gels") { intField("Start At", $m.gelStart) }
            }.padding(.top, 8)
        }
    }

    private var showFile: some View {
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            CompatBox(pickingShow: $pickingShow).environmentObject(m)
            if !m.status.isEmpty { Text(m.status).font(.callout).foregroundStyle(m.statusIsError ? Color.red : Theme.inkDim).fixedSize(horizontal: false, vertical: true) }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }
    }

    private var console: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Console IP Address").font(.callout); Spacer(); TextField("", text: $m.host).textFieldStyle(.roundedBorder).frame(width: 180) }
            intField("UDP Port", $m.port)
            Button(m.sending ? "Sending…" : "Send to Eos") { m.sendOSC() }
                .disabled(m.selected.isEmpty || m.host.trimmingCharacters(in: .whitespaces).isEmpty || m.sending)
            Spacer()
        }.padding(.top, 8)
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Save Current Setup") { m.saveTemplate() }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(m.templates) { t in
                        HStack {
                            Text(t.name).lineLimit(1)
                            Spacer()
                            Button("Apply") { m.apply(t) }.controlSize(.small)
                            Button("Delete", role: .destructive) { m.deleteTemplate(t) }.controlSize(.small)
                        }.padding(.horizontal, 12).frame(height: 34)
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
            Spacer(minLength: 0)
        }.padding(.top, 8)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("ETC Fixture Library") {
                VStack(alignment: .leading, spacing: 10) {
                    if m.fixtureIndex.isEmpty && m.calibration == nil {
                        Label("No Library Loaded", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    } else {
                        row("File", m.libraryName ?? "unknown")
                        if let v = version { row("Version", v) }
                        if let d = m.libraryDate { row("Loaded", d.formatted(date: .abbreviated, time: .shortened)) }
                        row("Fixture personalities", "\(m.fixtureIndex.count)")
                        if m.manufacturers.isEmpty { Label("Manufacturer names are missing. Choose the library zip again to add them.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption) }
                        row("Color calibration records", "\(m.calibration?.records.count ?? 0)")
                    }
                    HStack {
                        Button(m.calBusy ? "Reading…" : (m.fixtureIndex.isEmpty ? "Choose Library Zip" : "Update From a Newer Zip")) { picking = true }
                            .disabled(m.calBusy)
                        if !m.fixtureIndex.isEmpty || m.calibration != nil { Button("Remove") { m.clearCalibration() }.disabled(m.calBusy) }
                        if m.calBusy { ProgressView().controlSize(.small) }
                    }
                    if !m.status.isEmpty { Text(m.status).font(.caption).foregroundStyle(m.statusIsError ? Color.red : Color.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            Spacer()
        }.padding(.top, 8)
    }

    private func row(_ k: LocalizedStringKey, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).lineLimit(1).truncationMode(.middle) }.font(.callout)
    }
}
