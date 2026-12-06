import Foundation

/// Standard gel palette numbering: the gel's own number is the palette number.
/// Lee 201 -> 201, Rosco 201 -> 201.1, Gam 201 -> 201.2 (suffixes are adjustable).
struct GelNumbering: Equatable {
    var enabled = true
    var lee = 0
    var rosco = 1
    var gam = 2
    var loneWhole = true   // a number only one brand makes takes the whole number (Rosco 5 -> 5, not 5.1)
    var ecolour = 3        // Rosco e-colour+ reuses Lee-style numbers, so it gets its own suffix

    func suffix(for brand: String) -> Int {
        switch brand {
        case "Lee": return lee
        case "Gam": return gam
        case "Rosco e-colour+": return ecolour
        default: return rosco
        }
    }

    /// "201", "201.1" ... or nil if the gel code has no plain number (e.g. "G105X").
    func number(for gel: Gel) -> String? {
        guard enabled, let base = Self.baseNumber(gel.id) else { return nil }
        if loneWhole, Self.brandsAt[base]?.count == 1 { return String(base) }
        let s = suffix(for: gel.brand)
        return s == 0 ? String(base) : "\(base).\(s)"
    }

    /// Which brands make each plain gel number, over the whole catalogue (so numbers don't shift as the selection changes).
    static let brandsAt: [Int: Set<String>] = {
        var d: [Int: Set<String>] = [:]
        for g in GelCatalog.all { if let n = baseNumber(g.id) { d[n, default: []].insert(g.brand) } }
        return d
    }()

    /// L002 -> 2, R4515 -> 4515, G105X -> nil
    static func baseNumber(_ id: String) -> Int? {
        let digitsStart = id.firstIndex(where: \.isNumber) ?? id.endIndex
        let digits = id[digitsStart...]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), id[..<digitsStart].allSatisfy(\.isLetter) else { return nil }
        return Int(digits)
    }

    /// Sort key for palette numbers like "201.1".
    static func value(_ number: String) -> Double { Double(number) ?? .greatestFiniteMagnitude }
}
