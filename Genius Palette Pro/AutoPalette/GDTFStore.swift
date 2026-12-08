import CryptoKit
import Foundation
import SwiftUI

/// A fixture downloaded from GDTF Share. It lives here, apart from the show, until you add it.
struct StoredGDTF: Codable, Identifiable, Hashable {
    var id: String            // the GDTF Share fixture uuid, so a newer revision replaces the older one
    var manufacturer: String
    var fixture: String
    var revision: String
    var lastModified: Double
    var official: Bool
    var file: String
    var title: String { [manufacturer, fixture].filter { !$0.isEmpty }.joined(separator: " ") }
}

@MainActor
final class GDTFStore: ObservableObject {
    @Published private(set) var items: [StoredGDTF] = []
    private let dir: URL
    private var index: URL { dir.appendingPathComponent("index.json") }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("AutoPalette/GDTFLibrary", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: index), let l = try? JSONDecoder().decode([StoredGDTF].self, from: d) {
            items = l.filter { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.file).path) }
        }
    }

    func has(_ e: ShareEntry) -> StoredGDTF? { items.first { $0.id == e.uuid } }
    func current(_ e: ShareEntry) -> Bool { (has(e)?.lastModified ?? -1) >= (e.lastModified ?? 1) }

    func add(_ e: ShareEntry, data: Data) throws {
        let file = "\(e.uuid).gdtf"
        try data.write(to: dir.appendingPathComponent(file), options: .atomic)
        let s = StoredGDTF(id: e.uuid, manufacturer: e.manufacturer, fixture: e.fixture, revision: e.revision, lastModified: e.lastModified ?? 1, official: e.official, file: file)
        items.removeAll { $0.id == s.id }
        items.append(s)
        items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: index, options: .atomic) }
    }

    /// Adds a GDTF file the user imported by hand, keyed by its content so importing it again doesn't duplicate it.
    func addFile(data: Data, fixture: Fixture) throws {
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let file = "\(id).gdtf"
        try data.write(to: dir.appendingPathComponent(file), options: .atomic)
        let s = StoredGDTF(id: id, manufacturer: fixture.manufacturer, fixture: fixture.name, revision: "Imported", lastModified: 1, official: false, file: file)
        items.removeAll { $0.id == s.id }
        items.append(s)
        items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: index, options: .atomic) }
    }

    func data(for s: StoredGDTF) -> Data? { try? Data(contentsOf: dir.appendingPathComponent(s.file)) }
}

/// Add Fixture, from the GDTF library: what you have downloaded, and a search of GDTF Share for single fixtures.
struct GDTFLibraryPicker: View {
    @EnvironmentObject var m: AppModel
    @ObservedObject var store: GDTFStore
    @ObservedObject var share: GDTFShareClient
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var words: [String] { search.lowercased().split(separator: " ").map(String.init) }
    private func added(_ s: StoredGDTF) -> Bool {
        guard let d = store.data(for: s) else { return false }
        let id = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
        return m.loaded.contains { $0.item.id == id }
    }
    private func match(_ s: String) -> Bool { let l = s.lowercased(); return words.allSatisfy { l.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $search).textFieldStyle(.plain)
            }
            .padding(8).background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(Theme.wash(0.07))).padding(12)
            Divider().overlay(Theme.hairline)
            if store.items.isEmpty {
                Text("No Downloaded Fixtures").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.items.filter { match($0.title) }) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.fixture)
                                Text("\(s.manufacturer) · \(s.revision)\(s.official ? " · Manufacturer" : "")").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if added(s) { Text("Added").font(.callout).foregroundStyle(.secondary) }
                            else { Button("Add to Show") { m.addStored(s); dismiss() } }
                        }
                    }
                }
            }
            Divider().overlay(Theme.hairline)
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(12)
        }
        .frame(width: 640, height: 520).background(Theme.bg)
    }
}
