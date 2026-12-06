import Foundation
import CryptoKit
import AppKit

struct LibraryItem: Codable, Identifiable, Hashable {
    var id: String            // SHA-256 of the file, so re-adding the same GDTF doesn't duplicate it
    var fileName: String
    var name: String
    var manufacturer: String
    var added: Date
    var eosID: String? = nil   // set when the fixture comes from the Eos library instead of a GDTF file
    var displayName: String { [manufacturer, name].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// The app's own fixture library: every GDTF you open is copied into
/// ~/Library/Application Support/.../AutoPalette/Library and listed here.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var items: [LibraryItem] = []
    private let dir: URL
    private var index: URL { dir.appendingPathComponent("index.json") }
    private var thumbs: [String: NSImage] = [:]

    var folder: URL { dir }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("AutoPalette/Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: index), let decoded = try? JSONDecoder().decode([LibraryItem].self, from: d) {
            items = decoded.filter { $0.eosID != nil || FileManager.default.fileExists(atPath: file(for: $0).path) }
        }
        if UserDefaults.standard.object(forKey: "libraryOrdered") == nil { sortItems(); UserDefaults.standard.set(true, forKey: "libraryOrdered") }
    }

    /// Manual order, set by dragging in the sidebar.
    func move(from: IndexSet, to: Int) { items.move(fromOffsets: from, toOffset: to); save() }

    func moveToEnd(id: String) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        move(from: IndexSet(integer: from), to: items.count)
    }

    /// Puts one fixture directly above another.
    func move(id: String, before target: String) {
        guard id != target, let from = items.firstIndex(where: { $0.id == id }), let to = items.firstIndex(where: { $0.id == target }) else { return }
        move(from: IndexSet(integer: from), to: to)
    }

    private func file(for item: LibraryItem) -> URL { dir.appendingPathComponent("\(item.id).gdtf") }

    private func sortItems() {
        items.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: index, options: .atomic) }
    }

    /// Stores the GDTF (or refreshes its entry) and returns its library item.
    @discardableResult
    func add(data: Data, fileName: String, fixture: Fixture) throws -> LibraryItem {
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let existing = items.first(where: { $0.id == id }) { return existing }
        let item = LibraryItem(id: id, fileName: fileName, name: fixture.name, manufacturer: fixture.manufacturer, added: Date())
        try data.write(to: file(for: item), options: .atomic)
        items.append(item)
        save()
        return item
    }

    /// Lists a fixture taken straight from the Eos library. No file is stored; it is rebuilt from the library when needed.
    @discardableResult
    func addEos(_ entry: LibEntry) -> LibraryItem {
        let id = "eos-" + entry.id
        if let existing = items.first(where: { $0.id == id }) { return existing }
        let item = LibraryItem(id: id, fileName: "Eos library", name: entry.title, manufacturer: "Eos library", added: Date(), eosID: entry.id)
        items.append(item)
        save()
        return item
    }

    func data(for item: LibraryItem) throws -> Data { try Data(contentsOf: file(for: item)) }

    func remove(_ item: LibraryItem) {
        if item.eosID == nil { try? FileManager.default.removeItem(at: file(for: item)) }
        items.removeAll { $0.id == item.id }
        thumbs[item.id] = nil
        save()
    }

    func thumbnail(for item: LibraryItem) -> NSImage? {
        if let t = thumbs[item.id] { return t }
        guard item.eosID == nil, let d = try? data(for: item), let png = GDTF.thumbnail(data: d), let img = Imaging.image(from: png, maxSide: 80) else { return nil }
        thumbs[item.id] = img
        return img
    }
}
