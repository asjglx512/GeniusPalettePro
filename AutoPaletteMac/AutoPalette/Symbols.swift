import SwiftUI

/// Simple drawn fixture symbols, used where a fixture has no image of its own (Eos library fixtures).
enum SymbolKind: String { case movingSpot, movingWash, led, profile, generic }

extension AppModel {
    /// Picks a symbol from the personality's parameters and the fixture name. Cached, since reading a personality isn't free.
    func symbolKind(for item: LibraryItem) -> SymbolKind {
        if let k = symbolCache[item.id] { return k }
        var kind = SymbolKind.generic
        if let eid = item.eosID, let entry = entryByID[eid], let p = EosFixtureLibrary.personality(entry) {
            let params = Set(p.channels.map(\.param))
            let name = (item.name + " " + entry.model).lowercased()
            let colour = !params.isDisjoint(with: [9, 10, 11, 12, 13, 14, 48, 51, 52, 53, 1719])
            if params.contains(2) && params.contains(3) {
                kind = name.contains("wash") || name.contains("beam fx") && colour && !params.contains(200) ? .movingWash : .movingSpot
            } else if colour { kind = .led }
            else if params.contains(79) || params.contains(73) || name.contains("profile") || name.contains("source four") || name.contains("s4") { kind = .profile }
        }
        symbolCache[item.id] = kind
        return kind
    }
}

struct FixtureSymbol: View {
    var kind: SymbolKind
    var line = Theme.hairline
    var accent = Theme.accent

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let o = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
            func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: o.x + x * s, y: o.y + y * s, width: w * s, height: h * s) }
            let lw = max(1.2, s * 0.05)
            func stroke(_ path: Path) { ctx.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)) }
            switch kind {
            case .movingSpot, .movingWash:
                var base = Path(); base.addRoundedRect(in: r(0.28, 0.86, 0.44, 0.08), cornerSize: CGSize(width: s * 0.03, height: s * 0.03)); stroke(base)
                var yoke = Path()
                yoke.move(to: p(0.17, 0.26)); yoke.addLine(to: p(0.17, 0.66))
                yoke.addQuadCurve(to: p(0.83, 0.66), control: p(0.5, 1.0))
                yoke.addLine(to: p(0.83, 0.26)); stroke(yoke)
                var head = Path(); head.addRoundedRect(in: r(0.30, 0.16, 0.40, 0.56), cornerSize: CGSize(width: s * 0.12, height: s * 0.12))
                ctx.fill(head, with: .color(line.opacity(0.18))); stroke(head)
                let lens = Path(ellipseIn: r(0.34, 0.12, 0.32, 0.12))
                if kind == .movingSpot { ctx.fill(lens, with: .color(accent)) }
                else { stroke(lens); ctx.fill(Path(ellipseIn: r(0.42, 0.145, 0.16, 0.06)), with: .color(accent)) }
            case .led:
                var panel = Path(); panel.addRoundedRect(in: r(0.12, 0.12, 0.76, 0.76), cornerSize: CGSize(width: s * 0.1, height: s * 0.1))
                ctx.fill(panel, with: .color(line.opacity(0.14))); stroke(panel)
                for row in 0..<3 { for col in 0..<3 {
                    ctx.fill(Path(ellipseIn: r(0.24 + Double(col) * 0.22, 0.24 + Double(row) * 0.22, 0.12, 0.12)), with: .color(accent.opacity(0.9)))
                } }
            case .profile:
                var stem = Path(); stem.move(to: p(0.62, 0.34)); stem.addLine(to: p(0.62, 0.14)); stem.move(to: p(0.48, 0.14)); stem.addLine(to: p(0.76, 0.14)); stroke(stem)
                var body = Path(); body.addRoundedRect(in: r(0.45, 0.34, 0.40, 0.34), cornerSize: CGSize(width: s * 0.04, height: s * 0.04))
                ctx.fill(body, with: .color(line.opacity(0.18))); stroke(body)
                var lens = Path()
                lens.move(to: p(0.45, 0.36)); lens.addLine(to: p(0.16, 0.24)); lens.addLine(to: p(0.16, 0.78)); lens.addLine(to: p(0.45, 0.66)); lens.closeSubpath()
                ctx.fill(lens, with: .color(accent.opacity(0.85))); stroke(lens)
            case .generic:
                var bulb = Path(); bulb.addEllipse(in: r(0.22, 0.10, 0.56, 0.56)); stroke(bulb)
                var neck = Path()
                neck.move(to: p(0.38, 0.62)); neck.addLine(to: p(0.38, 0.78)); neck.addLine(to: p(0.62, 0.78)); neck.addLine(to: p(0.62, 0.62))
                neck.move(to: p(0.42, 0.89)); neck.addLine(to: p(0.58, 0.89)); stroke(neck)
                ctx.fill(Path(ellipseIn: r(0.38, 0.26, 0.24, 0.24)), with: .color(accent.opacity(0.8)))
            }
        }
    }
}
