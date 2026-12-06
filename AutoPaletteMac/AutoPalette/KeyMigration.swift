import Foundation

/// Older projects stored palette identities with British spellings ("Colour Wheel"). They are read back as American ("Color Wheel").
enum KeyMigration {
    static func key(_ s: String) -> String { s.replacingOccurrences(of: "Colour ", with: "Color ") }
    static func keys(_ d: [String: String]) -> [String: String] { Dictionary(d.map { (key($0.key), $0.value) }, uniquingKeysWith: { a, _ in a }) }
    static func keys(_ a: [String]) -> [String] { a.map(key) }
    static func steps(_ t: [String: RigType]) -> [String: RigType] {
        t.mapValues { var r = $0; r.steps = r.steps.map { var s = $0; s.slot = s.slot.map(key); s.group = key(s.group); return s }; return r }
    }
}
