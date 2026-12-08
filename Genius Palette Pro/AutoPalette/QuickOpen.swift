import SwiftUI

extension Notification.Name {
    static let quickOpen = Notification.Name("quickOpen")
    static let focusSearch = Notification.Name("focusSearch")
    static let startExport = Notification.Name("startExport")
}

/// Search the whole app from one box: screens, actions, fixtures, macros and archive items.
struct QuickOpen: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var macroLib: MacroLibrary
    @ObservedObject private var store = ArchiveStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @FocusState private var focused: Bool

    struct Hit: Identifiable {
        let id = UUID()
        let group: String
        let title: String
        var detail = ""
        let icon: String
        let run: () -> Void
    }

    private var all: [Hit] {
        var out: [Hit] = []
        let go = String(localized: "Go To")
        func tab(_ t: AppModel.Tab, _ title: String, _ icon: String) {
            out.append(Hit(group: go, title: title, icon: icon) { m.tab = t })
        }
        tab(.fixture, String(localized: "Fixtures"), "lightbulb")
        tab(.rig, String(localized: "Rig Check"), "playpause.fill")
        tab(.macros, String(localized: "Macros"), "m.square")
        tab(.archive, String(localized: "Archive"), "archivebox")
        tab(.presets, String(localized: "Presets"), "square.grid.2x2")
        tab(.focus, String(localized: "Focus Palettes"), "scope")
        tab(.intensity, String(localized: "Intensity Palettes"), "sun.max")
        tab(.colourref, String(localized: "Color Palettes"), "paintpalette")
        tab(.beamref, String(localized: "Beam Palettes"), "rays")
        let act = String(localized: "Actions")
        out.append(Hit(group: act, title: String(localized: "Add Fixtures"), icon: "plus") { m.showEosPicker = true })
        out.append(Hit(group: act, title: String(localized: "Settings"), icon: "gearshape") { openAppSettings() })
        out.append(Hit(group: act, title: String(localized: "New Show"), icon: "doc.badge.plus") { m.requestNewShow() })
        out.append(Hit(group: act, title: String(localized: "Save Show"), icon: "square.and.arrow.down") { m.saveProject() })
        out.append(Hit(group: act, title: String(localized: "Start Window"), icon: "macwindow") { m.startOpen = true })
        let fx = String(localized: "Fixtures")
        for item in m.library.items {
            let name = item.name.isEmpty ? item.fileName : item.name
            out.append(Hit(group: fx, title: name, detail: m.maker(for: item), icon: "lightbulb") { m.show([item]); m.tab = .fixture })
        }
        let mc = String(localized: "Macros")
        for it in macroLib.items { out.append(Hit(group: mc, title: "\(it.number)  \(it.name)", icon: "m.square") { m.tab = .macros }) }
        let ar = String(localized: "Archive")
        for it in store.items.prefix(400) {
            out.append(Hit(group: ar, title: "\(it.number)  \(it.label)", detail: it.source, icon: "archivebox") { m.tab = .archive })
        }
        return out
    }

    private var hits: [Hit] {
        let words = q.lowercased().split(separator: " ").map(String.init)
        let list = words.isEmpty ? Array(all.prefix(14)) : all.filter { h in
            let hay = (h.title + " " + h.detail + " " + h.group).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        return Array(list.prefix(60))
    }

    private func go(_ h: Hit) { dismiss(); DispatchQueue.main.async { h.run() } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Everything", text: $q).textFieldStyle(.plain).font(.system(size: 17)).focused($focused)
                    .onSubmit { if let h = hits.first { go(h) } }
            }.padding(16)
            Divider().overlay(Theme.hairline)
            if hits.isEmpty {
                Text("No Matches").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(hits) { h in
                        Button { go(h) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: h.icon).frame(width: 22).foregroundStyle(Theme.accent)
                                Text(h.title).lineLimit(1)
                                if !h.detail.isEmpty { Text(h.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                Spacer()
                                Text(h.group).font(.caption).foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.listStyle(.plain)
            }
        }
        .frame(width: 560, height: 440).background(Theme.bg).appearance()
        .onAppear { focused = true }
    }
}

/// Every keyboard shortcut in one place.
struct ShortcutsView: View {
    private let groups: [(LocalizedStringKey, [(String, LocalizedStringKey)])] = [
        ("General", [("⌘N", "New Show"), ("⇧⌘O", "Open Show"), ("⌘S", "Save Show"), ("⇧⌘S", "Save Show As"), ("⌘O", "Import GDTF"),
                     ("⇧⌘A", "Add Fixtures"), ("⌘K", "Search Everything"), ("⌘F", "Search Fixtures"), ("⌘,", "Settings"), ("⌘Z", "Undo"), ("⇧⌘Z", "Redo")]),
        ("Go", [("⌘1", "Fixtures"), ("⌘2", "Rig Check"), ("⌘3", "Macros"), ("⌘4", "Archive"), ("⌘5", "Presets"), ("⌘6", "Focus Palettes"),
                ("⌘7", "Intensity Palettes"), ("⌘8", "Color Palettes"), ("⌘9", "Beam Palettes")]),
        ("Fixtures", [("Double-Click", "Properties"), ("Delete", "Remove From Library")]),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(groups.indices, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(groups[g].0).font(.system(size: Theme.fTitle, weight: .semibold))
                        ForEach(groups[g].1.indices, id: \.self) { r in
                            HStack {
                                Text(groups[g].1[r].1)
                                Spacer()
                                Text(groups[g].1[r].0).font(.system(.body, design: .monospaced)).foregroundStyle(Theme.accent)
                            }
                            Divider().overlay(Theme.hairline)
                        }
                    }
                }
            }.padding(28)
        }
        .frame(width: 420, height: 560).background(Theme.bg)
    }
}

#if canImport(AppKit)
enum Feedback {
    /// Opens a prefilled email to support with the app and system version, ready for the user to read and send.
    static func compose() {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let body = "\n\n--\nGenius Palette Pro \(v) (\(b))\n\(ProcessInfo.processInfo.operatingSystemVersionString)"
        var c = URLComponents(string: "mailto:support@geniuspalette.app")
        c?.queryItems = [URLQueryItem(name: "subject", value: "Genius Palette Pro Feedback"), URLQueryItem(name: "body", value: body)]
        if let u = c?.url { NSWorkspace.shared.open(u) }
    }
}
#endif
