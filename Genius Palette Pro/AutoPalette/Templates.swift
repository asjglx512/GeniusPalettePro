import SwiftUI
import AppKit

/// A saved palette setup: range step, which palette groups are switched off, gel picks. Applies to whatever fixtures are loaded.
struct PaletteTemplate: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var step: Double
    var boxRotate: Double
    var byType: Bool
    var skipGroups: [String]
    var gels: [String]
}

extension AppModel {
    static let templatesKey = "paletteTemplates.v1"

    var templates: [PaletteTemplate] {
        get { UserDefaults.standard.data(forKey: Self.templatesKey).flatMap { try? JSONDecoder().decode([PaletteTemplate].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.templatesKey); objectWillChange.send() }
    }

    func saveTemplate() {
        let alert = NSAlert()
        alert.messageText = "Save palette template"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Template name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let skipped = Set(palettes.filter { off.contains($0.key) }.map(\.group))
        let fullySkipped = skipped.filter { g in palettes.filter { $0.group == g }.allSatisfy { off.contains($0.key) } }
        var all = templates.filter { $0.name != name }
        all.append(PaletteTemplate(name: name, step: step, boxRotate: boxRotate, byType: byType, skipGroups: fullySkipped.sorted(), gels: Array(gelSelection)))
        templates = all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        setStatus("Saved template \(name)")
    }

    func apply(_ t: PaletteTemplate) {
        step = t.step; boxRotate = t.boxRotate
        gelSelection = Set(t.gels)
        let skip = Set(KeyMigration.keys(t.skipGroups))
        off = Set(palettes.filter { skip.contains($0.group) }.map(\.key))
        setStatus("Applied template \(t.name)")
    }

    func deleteTemplate(_ t: PaletteTemplate) { templates = templates.filter { $0.id != t.id } }
}
