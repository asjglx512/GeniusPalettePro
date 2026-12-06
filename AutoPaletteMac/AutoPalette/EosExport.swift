import Foundation
import Network

enum EosExport {
    /// Eos command-line strings. `channels[i]` is the reference channel for fixture i.
    /// Each palette sets its values on the reference channels, then records with those channels selected.
    static func commands(_ ps: [Palette], channels: [Int], byType: Bool = false, value: (ParamValue) -> Double = { $0.fallback ?? $0.value }) -> [String] {
        func ch(_ i: Int) -> Int { i < channels.count ? channels[i] : (channels.first ?? 1) }
        var out: [String] = []
        for p in ps {
            for v in p.values { out.append("Chan \(ch(v.fixture)) \(v.param) At \(g(value(v))) Enter") }
            let sel = Set(p.values.map { ch($0.fixture) }).sorted().map(String.init).joined(separator: " + ")
            out.append("Chan \(sel) Record \(p.type.rawValue) \(p.number)\(byType ? " By_Type" : "") Enter")
            out.append("\(p.type.rawValue) \(p.number) Label \(p.label) Enter")
        }
        return out
    }

    static func commandScript(_ ps: [Palette], channels: [Int], byType: Bool = false, value: (ParamValue) -> Double = { $0.fallback ?? $0.value }) -> String {
        commands(ps, channels: channels, byType: byType, value: value).joined(separator: "\n") + "\n"
    }

    static func csv(_ ps: [Palette], fixtureNames: [String] = [], value: (ParamValue) -> Double = { $0.fallback ?? $0.value }) -> String {
        func q(_ s: String) -> String {
            s.contains(where: { ",\"\n".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var lines = ["Palette Type,Number,Label,Group,Parameters"]
        for p in ps {
            let params = p.values.map { v in
                let n = fixtureNames.count > 1 && v.fixture < fixtureNames.count ? " [\(fixtureNames[v.fixture])]" : ""
                return "\(v.param)=\(g(value(v)))\(n)"
            }.joined(separator: "; ")
            lines.append([p.type.rawValue, String(p.number), p.label, p.group, params].map(q).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

enum OSCError: LocalizedError {
    case badAddress, notReady(String)
    var errorDescription: String? {
        switch self {
        case .badAddress: return "Enter a valid IP address / host and port."
        case .notReady(let m): return "Could not open the network connection: \(m)"
        }
    }
}

enum OSC {
    private static func pad(_ d: Data) -> Data { d + Data(count: 4 - d.count % 4) }

    static func message(address: String, string: String) -> Data {
        pad(Data(address.utf8)) + pad(Data(",s".utf8)) + pad(Data(string.utf8))
    }

    private final class Once { var done = false }

    static func send(_ cmds: [String], host: String, port: Int, delayMs: UInt64 = 50) async throws {
        guard !host.isEmpty, let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0 else { throw OSCError.badAddress }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: p, using: .udp)
        defer { conn.cancel() }

        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let once = Once()
            conn.stateUpdateHandler = { state in
                guard !once.done else { return }
                switch state {
                case .ready: once.done = true; c.resume()
                case .failed(let e): once.done = true; c.resume(throwing: OSCError.notReady(e.localizedDescription))
                case .waiting(let e): once.done = true; c.resume(throwing: OSCError.notReady(e.localizedDescription))
                default: break
                }
            }
            conn.start(queue: .global())
        }

        for cmd in cmds {
            let data = message(address: "/eos/newcmd", string: cmd)
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                conn.send(content: data, completion: .contentProcessed { err in
                    if let err { c.resume(throwing: err) } else { c.resume() }
                })
            }
            try await Task.sleep(nanoseconds: delayMs * 1_000_000)
        }
    }
}
