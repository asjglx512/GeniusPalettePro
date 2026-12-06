import Foundation
import Compression

enum ZipError: LocalizedError {
    case notZip, corrupt, entryNotFound(String), unsupported(Int)
    var errorDescription: String? {
        switch self {
        case .notZip: return "This file is not a GDTF (zip) archive."
        case .corrupt: return "The GDTF archive is damaged."
        case .entryNotFound(let n): return "\(n) not found inside the GDTF archive."
        case .unsupported(let m): return "Unsupported zip compression method \(m)."
        }
    }
}

/// Minimal zip reader (stored + deflate), enough for GDTF files. No dependencies.
struct ZipReader {
    struct Entry { let name: String; let method: Int; let compSize: Int; let size: Int; let localOffset: Int }
    private let data: Data

    init(data: Data) { self.data = Data(data) }   // re-base indices to 0

    private func u16(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    func entries() throws -> [Entry] {
        guard data.count >= 22 else { throw ZipError.notZip }
        var i = data.count - 22
        let lowest = max(0, data.count - 22 - 65535)
        while i >= lowest, u32(i) != 0x06054b50 { i -= 1 }
        guard i >= lowest else { throw ZipError.notZip }
        let count = u16(i + 10)
        var p = u32(i + 16)
        var out: [Entry] = []
        for _ in 0..<count {
            guard p + 46 <= data.count, u32(p) == 0x02014b50 else { throw ZipError.corrupt }
            let nlen = u16(p + 28), elen = u16(p + 30), clen = u16(p + 32)
            guard p + 46 + nlen <= data.count else { throw ZipError.corrupt }
            let name = String(decoding: data[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            out.append(Entry(name: name, method: u16(p + 10), compSize: u32(p + 20),
                             size: u32(p + 24), localOffset: u32(p + 42)))
            p += 46 + nlen + elen + clen
        }
        return out
    }

    func read(_ name: String) throws -> Data {
        guard let e = try entries().first(where: { $0.name == name }) else { throw ZipError.entryNotFound(name) }
        return try read(entry: e)
    }

    /// Reads several entries at once; missing or unreadable ones are skipped.
    func readAll(_ names: [String]) -> [String: Data] {
        guard let all = try? entries() else { return [:] }
        let byName = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String: Data] = [:]
        for n in names { if let e = byName[n], let d = try? read(entry: e) { out[n] = d } }
        return out
    }

    func read(entry e: Entry) throws -> Data {
        let lo = e.localOffset
        guard lo + 30 <= data.count, u32(lo) == 0x04034b50 else { throw ZipError.corrupt }
        let start = lo + 30 + u16(lo + 26) + u16(lo + 28)
        guard start + e.compSize <= data.count else { throw ZipError.corrupt }
        let comp = data[start..<(start + e.compSize)]
        switch e.method {
        case 0: return Data(comp)
        case 8:
            var out = Data(count: e.size)
            let n = out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                Data(comp).withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                    guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                          let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(d, e.size, s, comp.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard n == e.size else { throw ZipError.corrupt }
            return out
        default: throw ZipError.unsupported(e.method)
        }
    }
}
