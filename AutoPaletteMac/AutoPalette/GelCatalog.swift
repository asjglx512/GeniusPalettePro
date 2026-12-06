import Foundation

struct Gel: Identifiable, Hashable {
    let id: String          // e.g. "L106", "R27", "G250"
    let brand: String       // Lee, Rosco, Rosco e-colour+, Gam
    let name: String
    let r: Double, g: Double, b: Double   // display swatch, 0...1
    let x: Double, y: Double, Y: Double   // measured under tungsten (3200 K); Y in percent
    var spectrum: [Double]? = nil         // transmission 380-780 nm in 10 nm steps, when the dataset has it
    var title: String { "\(id) \(name)" }
}

/// Lee, Rosco and Gam colour data bundled with the app (Gels.json).
/// Source: github.com/eosti/color-filter-sds (MIT licence, see GelData-LICENSE.txt),
/// itself compiled from the manufacturers' published data.
enum GelCatalog {
    static let all: [Gel] = {
        struct Raw: Decodable { let id, brand, name: String; let rgb: [Double]; let x, y, Y: Double }
        guard let url = Bundle.main.url(forResource: "Gels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([Raw].self, from: data) else { return [] }
        let spectra: [String: [Double]] = Bundle.main.url(forResource: "GelSpectra", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: [Double]].self, from: $0) } ?? [:]
        return raw.map { Gel(id: $0.id, brand: $0.brand, name: $0.name,
                             r: $0.rgb[0] / 255, g: $0.rgb[1] / 255, b: $0.rgb[2] / 255, x: $0.x, y: $0.y, Y: $0.Y, spectrum: spectra[$0.id]) }
            .sorted { naturalLess($0.id, $1.id) }
    }()

    static let brands = ["Lee", "Rosco", "Rosco e-colour+", "Gam"]

    /// "L9" < "L10" < "L106": compare the letter prefix, then the number.
    private static func naturalLess(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedAscending
    }
}
