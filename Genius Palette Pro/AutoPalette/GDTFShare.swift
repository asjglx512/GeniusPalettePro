import SwiftUI
import Security

struct Lenient<T: Decodable>: Decodable { var v: T?; init(from d: Decoder) throws { v = try? T(from: d) } }

struct ShareMode: Decodable {
    var name: String
    var footprint: Int?
    private enum Keys: String, CodingKey { case name, dmxfootprint }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        footprint = try? c.decode(Int.self, forKey: .dmxfootprint)
    }
}

/// One fixture revision as listed by GDTF Share.
struct ShareEntry: Decodable, Identifiable {
    var rid: Int
    var fixture = ""
    var manufacturer = ""
    var revision = ""
    var lastModified: Double?
    var uploader: String?
    var uuid = ""
    var filesize: Double?
    var rating: Double?
    var modes: [ShareMode] = []
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        rid = try c.decode(Int.self, forKey: .rid)
        fixture = (try? c.decode(String.self, forKey: .fixture)) ?? ""
        manufacturer = (try? c.decode(String.self, forKey: .manufacturer)) ?? ""
        revision = (try? c.decode(String.self, forKey: .revision)) ?? ""
        lastModified = try? c.decode(Double.self, forKey: .lastModified)
        uploader = try? c.decode(String.self, forKey: .uploader)
        uuid = (try? c.decode(String.self, forKey: .uuid)) ?? String(rid)
        filesize = try? c.decode(Double.self, forKey: .filesize)
        rating = try? c.decode(Double.self, forKey: .rating)
        modes = ((try? c.decode([Lenient<ShareMode>].self, forKey: .modes)) ?? []).compactMap(\.v)
    }
    private enum Keys: String, CodingKey { case rid, fixture, manufacturer, revision, lastModified, uploader, uuid, filesize, rating, modes }
    var id: Int { rid }
    var official: Bool { (uploader ?? "").lowercased().hasPrefix("manuf") }
    /// Revision, DMX channels per mode and the community rating, as one line.
    var detail: String {
        var parts = [revision]
        let m = modes.filter { ($0.footprint ?? 0) > 0 }
        if !m.isEmpty { parts.append(m.prefix(3).map { "\($0.name) \($0.footprint!)" }.joined(separator: ", ") + (m.count > 3 ? " +\(m.count - 3)" : "") + " ch") }
        if let r = rating, r > 0 { parts.append(String(format: "%.1f★", r)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Remembers the GDTF Share password in the Keychain. If the Keychain refuses (a build signed without a profile), it falls back to a private file
/// inside the app's own sandbox container, and a password found there moves into the Keychain the next time it can.
private enum Keychain {
    private static let service = "com.geniuspalette.app.gdtfshare"
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
         kSecUseDataProtectionKeychain as String: true]
    }
    private static var file: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AutoPalette", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("gdtfshare.credential")
    }
    static func get(_ account: String) -> String? {
        var q = query(account); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty { return s }
        guard let d = try? Data(contentsOf: file), let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        set(s, account)   // an older build kept it in the file: move it into the Keychain if that works
        return s
    }
    static func set(_ value: String, _ account: String) {
        SecItemDelete(query(account) as CFDictionary)
        guard !value.isEmpty else { try? FileManager.default.removeItem(at: file); return }
        var q = query(account); q[kSecValueData as String] = Data(value.utf8)
        if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { try? FileManager.default.removeItem(at: file); return }
        try? Data(value.utf8).write(to: file, options: [.atomic, .completeFileProtection])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// Talks to the GDTF Share API: sign in, list every fixture, download the chosen manufacturers' files into the fixture library.
@MainActor
final class GDTFShareClient: ObservableObject {
    @Published var user = UserDefaults.standard.string(forKey: "gdtfshare.user") ?? ""
    @Published var password = Keychain.get("password") ?? ""
    @Published var signedIn = false
    @Published var stay = UserDefaults.standard.object(forKey: "gdtfshare.stay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(stay, forKey: "gdtfshare.stay") }
    }
    private var triedAuto = false
    @Published var busy = false
    @Published var status = ""
    @Published var entries: [ShareEntry] = []
    @Published var chosen: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "gdtfshare.makers") ?? []) {
        didSet { UserDefaults.standard.set(Array(chosen), forKey: "gdtfshare.makers") }
    }
    @Published var officialOnly = UserDefaults.standard.object(forKey: "gdtfshare.official") as? Bool ?? true {
        didSet { UserDefaults.standard.set(officialOnly, forKey: "gdtfshare.official") }
    }
    @Published var done = 0
    @Published var total = 0

    private var cookies: [HTTPCookie] = []
    private let base = "https://gdtf-share.com/apis/public/"
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false   // the session cookie is carried by hand, see `cookies`
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 60
        return URLSession(configuration: c)
    }()

    /// Newest revision of each fixture, optionally only the ones the manufacturer uploaded.
    var latest: [ShareEntry] {
        var best: [String: ShareEntry] = [:]
        for e in entries where !officialOnly || e.official {
            if let b = best[e.uuid], (b.lastModified ?? 0, b.rid) >= (e.lastModified ?? 0, e.rid) { continue }
            best[e.uuid] = e
        }
        return Array(best.values)
    }
    var makers: [(name: String, count: Int)] {
        Dictionary(grouping: latest, by: \.manufacturer).map { ($0.key, $0.value.count) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func signIn() async {
        busy = true; defer { busy = false }
        status = "Signing in"
        do {
            try await login()
            UserDefaults.standard.set(user, forKey: "gdtfshare.user"); Keychain.set(stay ? password : "", "password")
            status = "Reading the fixture list"
            try await loadList()
            status = "\(latest.count) fixtures from \(makers.count) manufacturers"
        } catch { signedIn = false; status = error.localizedDescription }
    }

    func signOut() { signedIn = false; entries = []; password = ""; Keychain.set("", "password"); status = ""; triedAuto = true }

    /// Signs in on its own once per launch when a user name and password were kept.
    func autoSignIn() async {
        guard !signedIn, !busy, !triedAuto, stay, !user.isEmpty, !password.isEmpty else { return }
        triedAuto = true
        await signIn()
    }

    private struct Failure: LocalizedError { var errorDescription: String? }

    private func login() async throws {
        var r = URLRequest(url: URL(string: base + "login.php")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["user": user, "password": password])
        let (data, resp) = try await session.data(for: r)
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if code == 401 { throw Failure(errorDescription: "GDTF Share did not accept that user name and password.") }
        guard code == 200 else { throw Failure(errorDescription: "GDTF Share answered with code \(code). \(Self.reply(data))") }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], (json["result"] as? Bool) == false {
            throw Failure(errorDescription: "GDTF Share refused the sign-in. \(Self.reply(data))")
        }
        if let http, let url = http.url {
            let fields = http.allHeaderFields.reduce(into: [String: String]()) { if let k = $1.key as? String, let v = $1.value as? String { $0[k] = v } }
            cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        }
        signedIn = true
    }

    /// The server's own words for a failure (never includes anything we sent).
    private static func reply(_ data: Data) -> String {
        if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let e = j["error"] as? String { return e }
        return String(String(decoding: data.prefix(160), as: UTF8.self).filter { !$0.isNewline })
    }

    /// A request for `url` carrying the session cookie from sign-in.
    private func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        for (k, v) in HTTPCookie.requestHeaderFields(with: cookies) { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }

    private func loadList() async throws {
        struct Reply: Decodable { var list: [Lenient<ShareEntry>]? }
        let (data, resp) = try await session.data(for: request(URL(string: base + "getList.php")!))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let note = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
            throw Failure(errorDescription: "GDTF Share list failed, code \(code). \(note.isEmpty ? Self.reply(data) : note) Cookies from sign-in: \(cookies.count).")
        }
        do { entries = try JSONDecoder().decode(Reply.self, from: data).list?.compactMap(\.v) ?? [] }
        catch { throw Failure(errorDescription: "The fixture list was not in the expected form: \(error.localizedDescription)") }
        if entries.isEmpty { throw Failure(errorDescription: "GDTF Share returned an empty fixture list.") }
    }

    private func fetch(_ rid: Int, retry: Bool = true) async throws -> Data {
        let (data, resp) = try await session.data(for: request(URL(string: base + "downloadFile.php?rid=\(rid)")!))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && retry { try await login(); return try await fetch(rid, retry: false) }
        guard code == 200, data.starts(with: [0x50, 0x4B]) else { throw Failure(errorDescription: "Download failed for revision \(rid) (code \(code)).") }
        return data
    }

    private func clean(_ s: String) -> String { s.components(separatedBy: CharacterSet(charactersIn: "/\\:@")).joined(separator: " ").trimmingCharacters(in: .whitespaces) }

    /// Downloads the newest revision of every fixture from the ticked manufacturers into the GDTF library. Revisions already there are skipped.
    func download(into store: GDTFStore) async {
        let todo = latest.filter { chosen.contains($0.manufacturer) && !store.current($0) }
        guard !todo.isEmpty else { status = "Everything chosen is already downloaded"; return }
        busy = true; done = 0; total = todo.count; defer { busy = false }
        var failed = 0, added = 0
        var iterator = todo.makeIterator()
        await withTaskGroup(of: (ShareEntry, Data?).self) { group in
            func next() { if let e = iterator.next() { group.addTask { (e, try? await self.fetch(e.rid)) } } }
            for _ in 0..<4 { next() }
            while let (e, data) = await group.next() {
                done += 1
                if let data, (try? GDTF.load(data: data)) != nil, (try? store.add(e, data: data)) != nil { added += 1 } else { failed += 1 }
                next()
            }
        }
        status = "Downloaded \(added) fixtures" + (failed > 0 ? ", \(failed) failed" : "")
    }

    /// Downloads one fixture into the GDTF library.
    func downloadOne(_ e: ShareEntry, into store: GDTFStore) async {
        busy = true; defer { busy = false }
        do {
            let data = try await fetch(e.rid)
            _ = try GDTF.load(data: data)
            try store.add(e, data: data)
            status = "Downloaded \(e.fixture)"
        } catch { status = "Could not download \(e.fixture): \(error.localizedDescription)" }
    }
}

struct GDTFShareView: View {
    @ObservedObject var c: GDTFShareClient
    @ObservedObject var store: GDTFStore
    @State private var search = ""

    @State private var sel: String?
    @State private var open: Set<String> = []

    private struct Row { var maker: String; var count = 0; var entry: ShareEntry?; var id: String { entry.map { "f:\($0.id)" } ?? "m:" + maker } }
    private var rows: [Row] {
        shown.flatMap { mk -> [Row] in
            var out = [Row(maker: mk.name, count: mk.count)]
            if open.contains(mk.name) || !search.isEmpty { out += fixtures(of: mk.name).map { Row(maker: mk.name, entry: $0) } }
            return out
        }
    }
    private var current: Row? { rows.first { $0.id == sel } }
    private func move(_ d: Int) {
        let r = rows
        guard !r.isEmpty else { return }
        let i = r.firstIndex { $0.id == sel } ?? (d > 0 ? -1 : r.count)
        sel = r[max(0, min(r.count - 1, i + d))].id
    }
    private func setOpen(_ m: String, _ on: Bool) { if on { open.insert(m) } else { open.remove(m) } }
    private func toggleOpen(_ m: String) { setOpen(m, !open.contains(m)) }

    private var shown: [(name: String, count: Int)] {
        let w = search.lowercased()
        return c.makers.filter { w.isEmpty || $0.name.lowercased().contains(w) || !fixtures(of: $0.name).isEmpty }
    }

    /// A manufacturer's fixtures; a search that doesn't match the manufacturer narrows them.
    private func fixtures(of maker: String) -> [ShareEntry] {
        let w = search.lowercased()
        let all = c.latest.filter { $0.manufacturer == maker }.sorted { $0.fixture.localizedCaseInsensitiveCompare($1.fixture) == .orderedAscending }
        return w.isEmpty || maker.lowercased().contains(w) ? all : all.filter { $0.fixture.lowercased().contains(w) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !c.signedIn {
                GDTFLoginCard(c: c)
            } else {
                HStack {
                    TextField("Search Manufacturers", text: $search).textFieldStyle(.roundedBorder)
                    Toggle("Manufacturer Files Only", isOn: $c.officialOnly).checkbox()
                    Button("Sign Out") { c.signOut() }
                }
                ScrollViewReader { proxy in
                    List(selection: $sel) {
                        ForEach(rows, id: \.id) { r in
                            Group {
                                if let e = r.entry {
                                    HStack {
                                        Text(e.fixture).lineLimit(1)
                                        Text(e.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        Spacer()
                                        if store.current(e) { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                                        else { Button(store.has(e) == nil ? "Download" : "Update") { Task { await c.downloadOne(e, into: store) } }.controlSize(.small).disabled(c.busy) }
                                    }.padding(.leading, 36).frame(height: 28)
                                } else {
                                    HStack(spacing: 6) {
                                        Image(systemName: "chevron.right").font(.system(size: Theme.fCaption, weight: .semibold)).foregroundStyle(.secondary)
                                            .rotationEffect(.degrees(open.contains(r.maker) || !search.isEmpty ? 90 : 0)).frame(width: 14)
                                            .contentShape(Rectangle()).onTapGesture { toggleOpen(r.maker) }
                                        Toggle(isOn: Binding(get: { c.chosen.contains(r.maker) }, set: { if $0 { c.chosen.insert(r.maker) } else { c.chosen.remove(r.maker) } })) {
                                            HStack { Text(r.maker); Spacer(); Text("\(r.count)").foregroundStyle(.secondary) }
                                        }.checkbox()
                                    }
                                }
                            }.tag(r.id)
                        }
                    }
                    .focusable().focusEffectDisabled()
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.rightArrow) { if let r = current, r.entry == nil { setOpen(r.maker, true) }; return .handled }
                    .onKeyPress(.leftArrow) {
                        if let r = current { if r.entry != nil { sel = "m:" + r.maker } else { setOpen(r.maker, false) } }
                        return .handled
                    }
                    .onKeyPress(.space) {
                        if let r = current, r.entry == nil { if c.chosen.contains(r.maker) { c.chosen.remove(r.maker) } else { c.chosen.insert(r.maker) } }
                        return .handled
                    }
                    .onChange(of: sel) { _, v in if let v { proxy.scrollTo(v) } }
                }
                .frame(minHeight: 190)
                HStack {
                    Button("Download Chosen") { Task { await c.download(into: store) } }.disabled(c.chosen.isEmpty || c.busy)
                    if c.busy && c.total > 0 { ProgressView(value: Double(c.done), total: Double(c.total)).frame(width: 140); Text("\(c.done) / \(c.total)").font(.caption.monospacedDigit()) }
                    Spacer()
                    Text("\(c.chosen.count) chosen").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !c.status.isEmpty { Text(c.status).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .task { await c.autoSignIn() }
    }
}


/// The sign-in card: what GDTF Share is, the account fields, and the credit the GDTF Share terms ask for.
struct GDTFLoginCard: View {
    @ObservedObject var c: GDTFShareClient

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            GDTFLogo(height: 56)
            Text("Fixture profiles from manufacturers and the lighting community.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var fields: some View {
        VStack(spacing: 10) {
            HStack { Text("User Name").font(.callout); Spacer(); TextField("", text: $c.user).textFieldStyle(.roundedBorder).frame(width: 260) }
            HStack {
                Text("Password").font(.callout); Spacer()
                SecureField("", text: $c.password).textFieldStyle(.roundedBorder).frame(width: 260).onSubmit { Task { await c.signIn() } }
            }
        }
    }

    private var actions: some View {
        HStack {
            Toggle("Stay Signed In", isOn: $c.stay).checkbox()
            Spacer()
            if c.busy { ProgressView().controlSize(.small) }
            Button("Sign In") { Task { await c.signIn() } }.disabled(c.user.isEmpty || c.password.isEmpty || c.busy)
        }
    }

    private var credit: some View {
        HStack {
            Text("Powered by GDTF").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            Link("Create an Account", destination: URL(string: "https://gdtf-share.com")!).font(.caption)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            fields
            actions
            if !c.status.isEmpty { Text(c.status).font(.caption).foregroundStyle(.secondary) }
            Divider()
            credit
        }
        .padding(18)
        .frame(maxWidth: 480)
        .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
        .frame(maxWidth: .infinity)
    }
}


/// The official GDTF logo. Its wordmark is dark, so it always sits on a white tile.
struct GDTFLogo: View {
    var height: CGFloat
    var body: some View {
        Image("GDTFLogo").resizable().scaledToFit().frame(height: height)
            .padding(8).background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(Color.white))
    }
}
