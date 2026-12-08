import SwiftUI

/// A saved palette setup: range step, which palette groups are switched off, gel picks. Applies to whatever fixtures are loaded.
struct PaletteTemplate: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var step: Double
    var boxRotate: Double
    var byType: Bool
    var skipGroups: [String]
    var gels: [String]
    var colorStart: Int? = nil, beamStart: Int? = nil, gelStart: Int? = nil
    var rig: RigDefaults? = nil
}

/// What a new Rig Check list starts with.
struct RigDefaults: Codable, Equatable {
    var startsFull = true, releases = false, link = LinkMode.hang.rawValue
    var oneList = false, linkLists = true
    var times = AutoRig.defaults.map(\.time), hangs = AutoRig.defaults.map(\.hang)

    static let key = "rigcheck.defaults.v1"
    static var saved: RigDefaults? {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(RigDefaults.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key) }
    }
}

extension AppModel {
    static let templatesKey = "paletteTemplates.v1"

    var templates: [PaletteTemplate] {
        get { UserDefaults.standard.data(forKey: Self.templatesKey).flatMap { try? JSONDecoder().decode([PaletteTemplate].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.templatesKey); objectWillChange.send() }
    }

    func saveTemplate() {
        Dialog.prompt(title: "Save Palette Template", placeholder: "Template Name", button: "Save") { [self] text in
            let name = text.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            store(template: name)
        }
    }

    private func store(template name: String) {
        let skipped = Set(palettes.filter { off.contains($0.key) }.map(\.group))
        let fullySkipped = skipped.filter { g in palettes.filter { $0.group == g }.allSatisfy { off.contains($0.key) } }
        var all = templates.filter { $0.name != name }
        var d = RigDefaults.saved ?? RigDefaults()
        if let t = rig?.types.values.first { d.startsFull = t.startsFull; d.releases = t.releases; d.link = t.linkMode.rawValue }
        if let r = rig { d.oneList = r.oneList; d.linkLists = r.linkLists }
        all.append(PaletteTemplate(name: name, step: step, boxRotate: boxRotate, byType: byType, skipGroups: fullySkipped.sorted(), gels: Array(gelSelection),
                                   colorStart: colorStart, beamStart: beamStart, gelStart: gelStart, rig: d))
        templates = all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        setStatus("Saved template \(name)")
    }

    func apply(_ t: PaletteTemplate) {
        step = t.step; boxRotate = t.boxRotate
        gelSelection = Set(t.gels)
        if let v = t.colorStart { colorStart = v }
        if let v = t.beamStart { beamStart = v }
        if let v = t.gelStart { gelStart = v }
        if let d = t.rig {
            RigDefaults.saved = d
            rig?.apply(defaults: d)
        }
        let skip = Set(KeyMigration.keys(t.skipGroups))
        off = Set(palettes.filter { skip.contains($0.group) }.map(\.key))
        setStatus("Applied template \(t.name)")
    }

    func deleteTemplate(_ t: PaletteTemplate) { templates = templates.filter { $0.id != t.id } }
}
