import SwiftUI
import UniformTypeIdentifiers

/// Shows the app has been opened before: the last few shows, newest first, kept as security-scoped bookmarks so the sandbox lets them reopen.
struct RecentShow: Codable, Identifiable {
    var name: String
    var bookmark: Data
    var id: String { name + String(bookmark.count) + String(bookmark.prefix(8).hashValue) }
}

enum RecentShows {
    private static let key = "recentShows"
    static func load() -> [RecentShow] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentShow].self, from: $0) } ?? []
    }
    static func resolve(_ r: RecentShow) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: r.bookmark, options: .scoped, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
    static func add(_ url: URL) {
        guard let b = try? url.bookmarkData(options: .scoped) else { return }
        var all = load().filter { resolve($0)?.standardizedFileURL != url.standardizedFileURL }
        all.insert(RecentShow(name: url.deletingPathExtension().lastPathComponent, bookmark: b), at: 0)
        if let d = try? JSONEncoder().encode(Array(all.prefix(10))) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func remove(_ r: RecentShow) {
        let all = load().filter { $0.id != r.id }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: key) }
    }
}

struct BetaBadge: View {
    var size: CGFloat = 13
    var body: some View {
        Text("BETA").font(.system(size: size, weight: .heavy)).tracking(1.2)
            .padding(.horizontal, size * 0.6).padding(.vertical, size * 0.25)
            .foregroundStyle(.white).background(Capsule().fill(Color(red: 0.88, green: 0.16, blue: 0.16)))
    }
}

/// The window the app opens on: the logo and library status on the left, recent shows on the right.
struct StartView: View {
    @EnvironmentObject var m: AppModel
    @State private var recents: [RecentShow] = []
    @State private var pickingLibrary = false

    /// The library's build number, as it appears in the zip's file name (EOS_FixtureLib_3.3.10.10.zip).
    private var libraryBuild: String? {
        m.libraryName?.range(of: #"\d+(\.\d+)+"#, options: .regularExpression).map { String(m.libraryName![$0]) }
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "Version \(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        HStack(spacing: 0) {
            left
            Rectangle().fill(Theme.hairline).frame(width: 1)
            right.frame(width: Platform.startPanelWidth)
        }
        .background(Theme.bg)
        .ignoresSafeArea()
        .onAppear {
            // Shows opened before the list existed: the last one is still remembered.
            if RecentShows.load().isEmpty, let b = UserDefaults.standard.data(forKey: "lastProject") {
                var stale = false
                if let url = try? URL(resolvingBookmarkData: b, options: .scoped, relativeTo: nil, bookmarkDataIsStale: &stale), FileManager.default.fileExists(atPath: url.path) { RecentShows.add(url) }
            }
            recents = RecentShows.load()
        }
        .fileImporter(isPresented: $pickingLibrary, allowedContentTypes: [.zip]) { r in
            if case .success(let url) = r { m.importCalibration(url: url) }
        }
    }

    private var left: some View {
        VStack(spacing: 0) {
            Spacer()
            HStack(spacing: 18) {
                BrandMark(height: 128)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Genius Palette Pro").font(.system(size: 46, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    BetaBadge()
                }
            }
            libraryCard.padding(.top, 36).padding(.horizontal, 60)
            Spacer()
            HStack {
                Text(version).font(.callout).foregroundStyle(.secondary)
                Spacer()
                LanguageMenu()
            }.padding(.horizontal, 30).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
    }

    private var libraryCard: some View {
        let empty = m.fixtureIndex.isEmpty
        let incomplete = !empty && m.manufacturers.isEmpty
        return HStack(spacing: 12) {
            Image(systemName: (empty || incomplete) ? "exclamationmark.circle" : "checkmark.circle")
                .font(.system(size: 22)).foregroundStyle((empty || incomplete) ? Color.orange : Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.calBusy ? "Reading Eos Library…" : (empty ? "Eos Library Not Loaded" : (incomplete ? "Eos Library Incomplete" : "Eos Library Loaded"))).font(.system(size: 16, weight: .semibold))
                if m.statusIsError, !m.calBusy, empty || incomplete {
                    Text(m.status).font(.callout).foregroundStyle(.red).lineLimit(2)
                } else if !empty, !incomplete, let b = libraryBuild { Text("Build \(b)").font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if m.calBusy {
                ProgressView().controlSize(.small)
            } else if empty {
                Button("Load Library") { pickingLibrary = true }.disabled(m.calBusy)
            } else if incomplete {
                Button("Reload Library") { pickingLibrary = true }.disabled(m.calBusy)
            } else {
                Text("\(m.fixtureIndex.count) Fixtures").font(.callout).foregroundStyle(.secondary)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard !m.calBusy, let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == "zip" else { return }
                DispatchQueue.main.async { m.importCalibration(url: url) }
            }
            return true
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline))
    }

    private var right: some View {
        VStack(spacing: 0) {
            Text("Recent Shows").font(.system(size: 20, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 52).padding(.bottom, 14)
            Divider().overlay(Theme.hairline)
            if !m.library.items.isEmpty {
                Button { m.startOpen = false } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.customName.flatMap { $0.isEmpty ? nil : $0 } ?? "Current Show").font(.system(size: Theme.fTitle, weight: .semibold)).lineLimit(1)
                        Text("\(m.library.items.count) Fixtures").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
            if recents.isEmpty {
                Text("No recent shows yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(24)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(recents) { r in
                            if let url = RecentShows.resolve(r) {
                                Button { m.openProject(url: url) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.name).font(.system(size: Theme.fTitle, weight: .semibold)).lineLimit(1)
                                        Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                .contextMenu { Button("Remove From List") { RecentShows.remove(r); recents = RecentShows.load() } }
                            }
                        }
                    }.padding(12)
                }
            }
            Divider().overlay(Theme.hairline)
            HStack(spacing: 12) {
                Button { m.openProject() } label: { Text("Open").frame(maxWidth: .infinity) }
                Button { m.requestNewShow() } label: { Label("New Show", systemImage: "plus").frame(maxWidth: .infinity) }
                if !m.templates.isEmpty {
                    Menu {
                        ForEach(m.templates) { t in Button(t.name) { m.requestNewShow(from: t) } }
                    } label: { Label("From Template", systemImage: "square.stack").frame(maxWidth: .infinity) }
                }
            }
            .controlSize(.large).padding(16)
        }
        .background(Theme.panel)
    }
}

/// Sizes the window to its job: a small fixed window for the start screen, then back to the size it was for the show.
#if canImport(AppKit)
struct WindowSizer: NSViewRepresentable {
    var startOpen: Bool
    static let startSize = NSSize(width: 980, height: 670)
    private static let key = "mainWindowFrame"
    private static let fallback = NSSize(width: 1800, height: 1050)

    final class Coordinator {
        var observers: [NSObjectProtocol] = []
        var start: Bool?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let c = context.coordinator
        DispatchQueue.main.async {
            guard let w = view.window else { return }
            if c.observers.isEmpty {
                for n in [NSWindow.didEndLiveResizeNotification, NSWindow.didMoveNotification] {
                    c.observers.append(NotificationCenter.default.addObserver(forName: n, object: w, queue: .main) { _ in
                        if c.start == false, w.frame.width >= 1100 { UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: Self.key) }
                    })
                }
            }
            if c.start == startOpen { return }
            c.start = startOpen
            if startOpen {
                if w.frame.width >= 1100 { UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: Self.key) }
                let s = Self.startSize, f = w.frame
                let origin = NSPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2)
                w.styleMask.remove(.resizable)
                w.setFrame(NSRect(origin: origin, size: s), display: true, animate: false)
                w.center()
            } else {
                w.styleMask.insert(.resizable)
                var f = UserDefaults.standard.string(forKey: Self.key).map(NSRectFromString) ?? .zero
                if f.width < 1100 || f.height < 560 {
                    let screen = w.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
                    let s = NSSize(width: min(Self.fallback.width, screen.width), height: min(Self.fallback.height, screen.height))
                    f = NSRect(x: screen.midX - s.width / 2, y: screen.midY - s.height / 2, width: s.width, height: s.height)
                }
                w.setFrame(f, display: true, animate: true)
            }
        }
    }
}
#endif


/// The Palette Stack mark on its own, without the dock icon's rounded square: three stacked cards.
struct BrandMark: View {
    var height: CGFloat = 120
    private static let box = CGRect(x: 0.22, y: 0.175, width: 0.57, height: 0.59)

    var body: some View {
        Canvas { ctx, size in
            let s = size.width / Self.box.width
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: (x - Self.box.minX) * s, y: (y - Self.box.minY) * s, width: w * s, height: h * s)
            }
            func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - Self.box.minX) * s, y: (y - Self.box.minY) * s) }
            let w = 0.5
            let cards: [(Double, Double, Color)] = [
                (0.22, 0.175, Color(red: 78 / 255, green: 84 / 255, blue: 104 / 255)),
                (0.255, 0.22, Color(red: 104 / 255, green: 111 / 255, blue: 134 / 255)),
                (0.29, 0.265, Color(red: 245 / 255, green: 165 / 255, blue: 36 / 255)),
            ]
            for (k, c) in cards.enumerated() {
                let r = rect(c.0, c.1, w, w)
                let shape = Path(roundedRect: r, cornerRadius: w * 0.2 * s)
                ctx.fill(shape, with: .color(c.2))
                if k == 2 {
                    ctx.drawLayer { l in
                        l.clip(to: shape)
                        var white = Path(); white.move(to: pt(c.0, c.1 + w)); white.addLine(to: pt(c.0, c.1 + w * 0.42)); white.addLine(to: pt(c.0 + w * 0.58, c.1 + w)); white.closeSubpath()
                        l.fill(white, with: .color(.white))
                        var red = Path(); red.move(to: pt(c.0, c.1 + w)); red.addLine(to: pt(c.0, c.1 + w * 0.72)); red.addLine(to: pt(c.0 + w * 0.28, c.1 + w)); red.closeSubpath()
                        l.fill(red, with: .color(Color(red: 235 / 255, green: 64 / 255, blue: 52 / 255)))
                    }
                    ctx.fill(Path(roundedRect: rect(c.0 + w * 0.16, c.1 + w * 0.15, w * 0.34, w * 0.08), cornerRadius: w * 0.04 * s), with: .color(Color(red: 26 / 255, green: 18 / 255, blue: 4 / 255)))
                }
            }
        }
        .aspectRatio(Self.box.width / Self.box.height, contentMode: .fit)
        .frame(height: height)
    }
}
