import SwiftUI
import IOKit
import CryptoKit

/// Beta licensing through Keygen (keygen.sh). A key belongs to one Mac and expires; both are set by the policy in the Keygen dashboard.
/// The app only ever holds the tester's own key: it can validate and activate, never create licences.
enum Keygen {
    /// The Keygen account ID or slug (dashboard > Settings).
    static let account = "bada0389-7e32-48bf-a26e-4a10270250a1"
    static var base: URL { URL(string: "https://api.keygen.sh/v1/accounts/\(account)")! }

    /// A stable id for this Mac that the licence is tied to.
    static var fingerprint: String {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(svc) }
        let uuid = (IORegistryEntryCreateCFProperty(svc, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? "unknown"
        return SHA256.hash(data: Data(("gpp|" + uuid).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    struct Answer { var valid: Bool; var code: String; var id: String?; var expiry: Date?; var name: String? }
    struct Failure: LocalizedError { var errorDescription: String? }

    private static func request(_ path: String, key: String? = nil, body: [String: Any]) async throws -> (Int, [String: Any]) {
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = "POST"
        r.setValue("application/vnd.api+json", forHTTPHeaderField: "Content-Type")
        r.setValue("application/vnd.api+json", forHTTPHeaderField: "Accept")
        if let key { r.setValue("License \(key)", forHTTPHeaderField: "Authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        r.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
    }

    static func validate(_ key: String) async throws -> Answer {
        let (_, j) = try await request("licenses/actions/validate-key", body: ["meta": ["key": key, "scope": ["fingerprint": fingerprint]]])
        let meta = j["meta"] as? [String: Any] ?? [:]
        let data = j["data"] as? [String: Any]
        let attrs = data?["attributes"] as? [String: Any]
        let exp = (attrs?["expiry"] as? String).flatMap { parse($0) }
        return Answer(valid: meta["valid"] as? Bool ?? false, code: meta["code"] as? String ?? "UNKNOWN", id: data?["id"] as? String, expiry: exp, name: attrs?["name"] as? String)
    }

    static func activate(key: String, licenseID: String) async throws {
        let body: [String: Any] = ["data": ["type": "machines",
            "attributes": ["fingerprint": fingerprint, "platform": "macOS", "name": Host.current().localizedName ?? "Mac"],
            "relationships": ["license": ["data": ["type": "licenses", "id": licenseID]]]]]
        let (status, j) = try await request("machines", key: key, body: body)
        if status == 201 { return }
        let code = ((j["errors"] as? [[String: Any]])?.first?["code"] as? String) ?? ""
        throw Failure(errorDescription: code.contains("MACHINE_LIMIT") ? "This license is already in use on another Mac." : "Couldn't activate this license.")
    }

    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    static func message(for code: String) -> String {
        switch code {
        case "NOT_FOUND": return "That key isn't recognised."
        case "EXPIRED": return "This license has expired."
        case "SUSPENDED", "BANNED": return "This license has been switched off."
        case "TOO_MANY_MACHINES", "FINGERPRINT_SCOPE_MISMATCH": return "This license is already in use on another Mac."
        default: return "This license can't be used (\(code.lowercased().replacingOccurrences(of: "_", with: " ")))."
        }
    }
}

@MainActor
final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()
    /// Beta builds (built with BETA_LOCK, see tools/build-beta.sh) are always locked. In any other build the lock is a Beta switch, off by default.
    /// Master switch. While false, licensing is hidden everywhere and nothing is ever locked, whatever the build.
    static let available = false
    #if BETA_LOCK
    static var enabled: Bool { available }
    #else
    static var enabled: Bool { available && UserDefaults.standard.bool(forKey: "licensingOn") }
    #endif
    @Published private(set) var isLicensed = false
    @Published private(set) var name = ""
    @Published private(set) var expiry: Date?

    /// A tester who can't reach Keygen keeps working for this long after the last successful check.
    private let grace: TimeInterval = 14 * 86_400

    private init() { reload() }

    /// Reads the stored licence, then re-checks it with Keygen. Called at launch and when the Beta switch is turned on.
    func reload() {
        guard Self.enabled else { isLicensed = false; return }
        let d = UserDefaults.standard
        if let last = d.object(forKey: "licence.checked") as? Date, d.string(forKey: "licence.key") != nil, Date().timeIntervalSince(last) < grace,
           (d.object(forKey: "licence.expiry") as? Date).map({ $0 > Date() }) ?? true {
            isLicensed = true; name = d.string(forKey: "licence.name") ?? "Beta Tester"; expiry = d.object(forKey: "licence.expiry") as? Date
        }
        Task { await refresh() }
    }

    /// Re-checks the stored key with Keygen. Offline, the last good check stands until the grace period ends.
    func refresh() async {
        guard Self.enabled, let key = UserDefaults.standard.string(forKey: "licence.key") else { return }
        do {
            let a = try await Keygen.validate(key)
            if a.valid { store(a, key: key) } else { forget() }
        } catch { /* offline: keep what the last check allowed */ }
    }

    /// Returns nil on success, or what went wrong.
    func activate(key rawKey: String) async -> String? {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "Enter your license key." }
        guard !Keygen.account.isEmpty else { return "This build has no license server set." }
        do {
            var a = try await Keygen.validate(key)
            if !a.valid, ["NO_MACHINE", "NO_MACHINES", "FINGERPRINT_SCOPE_REQUIRED", "FINGERPRINT_SCOPE_EMPTY"].contains(a.code), let id = a.id {
                try await Keygen.activate(key: key, licenseID: id)
                a = try await Keygen.validate(key)
            }
            guard a.valid else { return Keygen.message(for: a.code) }
            store(a, key: key)
            return nil
        } catch let e as Keygen.Failure { return e.errorDescription }
        catch { return "Couldn't reach the license server." }
    }

    private func store(_ a: Keygen.Answer, key: String) {
        let d = UserDefaults.standard
        d.set(key, forKey: "licence.key"); d.set(Date(), forKey: "licence.checked")
        d.set(a.name ?? "Beta Tester", forKey: "licence.name"); d.set(a.expiry, forKey: "licence.expiry")
        name = a.name ?? "Beta Tester"; expiry = a.expiry; isLicensed = true
    }

    private func forget() {
        ["licence.key", "licence.checked", "licence.name", "licence.expiry"].forEach { UserDefaults.standard.removeObject(forKey: $0) }
        name = ""; expiry = nil; isLicensed = false
    }

    func remove() { forget() }
}

extension Notification.Name { static let needLicence = Notification.Name("needLicence") }

struct LicenseView: View {
    @ObservedObject var lic = LicenseManager.shared
    @State private var key = ""
    @State private var message = ""
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if lic.isLicensed {
                Label("Licensed", systemImage: "checkmark.seal.fill").font(.title3.bold()).foregroundStyle(.green)
                if let e = lic.expiry { Text("Expires \(e.formatted(date: .long, time: .omitted))").foregroundStyle(.secondary) }
                HStack { Spacer(); Button("Remove License from This Mac", role: .destructive) { lic.remove() } }
            } else {
                Text("Enter Your License Key").font(.title3.bold())
                TextField("License Key", text: $key)
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button(working ? "Checking…" : "Activate") {
                        working = true
                        Task { message = await lic.activate(key: key) ?? ""; working = false }
                    }
                    .buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction)
                    .disabled(working || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 420)
    }
}
