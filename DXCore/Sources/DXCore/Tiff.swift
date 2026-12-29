import Foundation

public enum TiffError: Error, Equatable {
    case notTiff
    case truncated
    case unsupported(String)
}

/// Where the rows of an uncompressed 32-bit float GeoTIFF lie in the file, and what they cover
public struct TiffLayout: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var rowsPerStrip: Int
    public var stripOffsets: [Int]
    public var littleEndian: Bool
    /// Top-left corner of the top-left cell
    public var originLon: Double
    public var originLat: Double
    public var scaleX: Double
    public var scaleY: Double

    public init(width: Int, height: Int, rowsPerStrip: Int, stripOffsets: [Int], littleEndian: Bool,
                originLon: Double, originLat: Double, scaleX: Double, scaleY: Double) {
        self.width = width
        self.height = height
        self.rowsPerStrip = rowsPerStrip
        self.stripOffsets = stripOffsets
        self.littleEndian = littleEndian
        self.originLon = originLon
        self.originLat = originLat
        self.scaleX = scaleX
        self.scaleY = scaleY
    }

    public var bytesPerRow: Int { width * 4 }

    public func offset(ofRow row: Int) -> Int {
        stripOffsets[row / rowsPerStrip] + (row % rowsPerStrip) * bytesPerRow
    }

    public func row(forLat lat: Double) -> Int {
        let r = Int(((originLat - lat) / scaleY).rounded(.down))
        return min(height - 1, max(0, r))
    }

    /// Bytes of whole rows; nil when the rows are not stored one after another
    public func byteRange(rows: ClosedRange<Int>) -> Range<Int>? {
        guard rows.lowerBound >= 0, rows.upperBound < height else { return nil }
        let start = offset(ofRow: rows.lowerBound)
        for r in rows {
            if offset(ofRow: r) != start + (r - rows.lowerBound) * bytesPerRow { return nil }
        }
        return start ..< (start + rows.count * bytesPerRow)
    }
}

struct TiffReader {
    let bytes: [UInt8]
    /// File offset of bytes[0]
    let base: Int
    let littleEndian: Bool

    func byte(_ at: Int) throws -> UInt8 {
        let i = at - base
        guard i >= 0, i < bytes.count else { throw TiffError.truncated }
        return bytes[i]
    }

    func u16(_ at: Int) throws -> UInt16 {
        let a = UInt16(try byte(at))
        let b = UInt16(try byte(at + 1))
        return littleEndian ? (a | (b << 8)) : ((a << 8) | b)
    }

    func u32(_ at: Int) throws -> UInt32 {
        var v: UInt32 = 0
        for i in 0 ..< 4 {
            let x = UInt32(try byte(at + i))
            if littleEndian { v |= x << UInt32(8 * i) } else { v = (v << 8) | x }
        }
        return v
    }

    func u64(_ at: Int) throws -> UInt64 {
        var v: UInt64 = 0
        for i in 0 ..< 8 {
            let x = UInt64(try byte(at + i))
            if littleEndian { v |= x << UInt64(8 * i) } else { v = (v << 8) | x }
        }
        return v
    }

    func ints(entry: Int, type: Int, count: Int) throws -> [Int] {
        let size: Int
        switch type {
        case 1: size = 1
        case 3: size = 2
        case 4: size = 4
        default: throw TiffError.unsupported("lauko tipas \(type)")
        }
        guard count >= 0, count <= 1_000_000 else { throw TiffError.unsupported("per daug reikšmių") }
        let at = size * count <= 4 ? entry + 8 : Int(try u32(entry + 8))
        var out: [Int] = []
        out.reserveCapacity(count)
        for i in 0 ..< count {
            switch size {
            case 1: out.append(Int(try byte(at + i)))
            case 2: out.append(Int(try u16(at + i * 2)))
            default: out.append(Int(try u32(at + i * 4)))
            }
        }
        return out
    }

    func doubles(entry: Int, type: Int, count: Int) throws -> [Double] {
        guard type == 12, count >= 1, count <= 64 else { throw TiffError.unsupported("lauko tipas \(type)") }
        let at = Int(try u32(entry + 8))
        var out: [Double] = []
        for i in 0 ..< count {
            out.append(Double(bitPattern: try u64(at + i * 8)))
        }
        return out
    }
}

public enum Tiff {
    /// Reads the first 8 bytes of a file
    public static func header(_ data: Data) throws -> (ifdOffset: Int, littleEndian: Bool) {
        let b = [UInt8](data)
        guard b.count >= 8 else { throw TiffError.truncated }
        let little: Bool
        if b[0] == 0x49, b[1] == 0x49 {
            little = true
        } else if b[0] == 0x4D, b[1] == 0x4D {
            little = false
        } else {
            throw TiffError.notTiff
        }
        let r = TiffReader(bytes: b, base: 0, littleEndian: little)
        guard try r.u16(2) == 42 else { throw TiffError.notTiff }
        return (Int(try r.u32(4)), little)
    }

    /// `data` is a part of the file that starts at `dataOffset` and holds the directory and the tables it points to
    public static func layout(data: Data, dataOffset: Int, ifdOffset: Int, littleEndian: Bool) throws -> TiffLayout {
        let r = TiffReader(bytes: [UInt8](data), base: dataOffset, littleEndian: littleEndian)
        let count = Int(try r.u16(ifdOffset))
        var width = 0
        var height = 0
        var bits = 0
        var compression = 1
        var format = 1
        var samples = 1
        var rowsPerStrip = 0
        var offsets: [Int] = []
        var scale: [Double] = []
        var tie: [Double] = []
        for i in 0 ..< count {
            let e = ifdOffset + 2 + i * 12
            let tag = Int(try r.u16(e))
            let type = Int(try r.u16(e + 2))
            let n = Int(try r.u32(e + 4))
            switch tag {
            case 256: width = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 257: height = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 258: bits = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 259: compression = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 273: offsets = try r.ints(entry: e, type: type, count: n)
            case 277: samples = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 278: rowsPerStrip = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 339: format = try r.ints(entry: e, type: type, count: n).first ?? 0
            case 33550: scale = try r.doubles(entry: e, type: type, count: n)
            case 33922: tie = try r.doubles(entry: e, type: type, count: n)
            default: break
            }
        }
        guard width > 0, height > 0, width <= 100_000, height <= 100_000 else { throw TiffError.unsupported("matmenys") }
        guard compression == 1 else { throw TiffError.unsupported("suspaustas failas") }
        guard bits == 32, format == 3, samples == 1 else { throw TiffError.unsupported("ne 32 bitų slankaus kablelio skaičiai") }
        if rowsPerStrip <= 0 || rowsPerStrip > height { rowsPerStrip = height }
        guard offsets.count == (height + rowsPerStrip - 1) / rowsPerStrip else { throw TiffError.unsupported("juostų lentelė") }
        guard scale.count >= 2, tie.count >= 6, scale[0] > 0, scale[1] > 0 else { throw TiffError.unsupported("nėra koordinačių") }
        return TiffLayout(width: width, height: height, rowsPerStrip: rowsPerStrip, stripOffsets: offsets,
                          littleEndian: littleEndian,
                          originLon: tie[3] - tie[0] * scale[0], originLat: tie[4] + tie[1] * scale[1],
                          scaleX: scale[0], scaleY: scale[1])
    }
}

/// Anything that gives a number for a place
public protocol Field {
    func value(at c: Coordinate) -> Float?
}

/// Some whole rows of a grid, kept as the bytes that came from the file
public struct GridWindow: Field, Sendable {
    public let firstRow: Int
    public let rowCount: Int
    public let width: Int
    public let originLat: Double
    public let originLon: Double
    public let scaleX: Double
    public let scaleY: Double
    public let littleEndian: Bool
    let raw: Data

    public init(layout: TiffLayout, rows: ClosedRange<Int>, raw: Data) throws {
        guard raw.count == rows.count * layout.bytesPerRow else { throw TiffError.truncated }
        firstRow = rows.lowerBound
        rowCount = rows.count
        width = layout.width
        originLat = layout.originLat
        originLon = layout.originLon
        scaleX = layout.scaleX
        scaleY = layout.scaleY
        littleEndian = layout.littleEndian
        self.raw = Data(raw)
    }

    public func lat(ofRow row: Int) -> Double { originLat - (Double(row) + 0.5) * scaleY }
    public func lon(ofColumn col: Int) -> Double { originLon + (Double(col) + 0.5) * scaleX }

    /// `row` counts from the top of the whole grid
    public func value(row: Int, column: Int) -> Float? {
        let r = row - firstRow
        guard r >= 0, r < rowCount, column >= 0, column < width else { return nil }
        let i = (r * width + column) * 4
        let bits: UInt32 = raw.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self) }
        let v = Float(bitPattern: littleEndian ? UInt32(littleEndian: bits) : UInt32(bigEndian: bits))
        // the writer marks missing cells with a huge number
        guard v.isFinite, v > -1000, v < 100_000 else { return nil }
        return v
    }

    public func value(at c: Coordinate) -> Float? {
        let row = Int(((originLat - c.lat) / scaleY).rounded(.down))
        var d = (c.lon - originLon).truncatingRemainder(dividingBy: 360)
        if d < 0 { d += 360 }
        return value(row: row, column: Int((d / scaleX).rounded(.down)))
    }
}
