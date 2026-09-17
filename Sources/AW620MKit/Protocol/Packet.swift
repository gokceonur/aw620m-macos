import Foundation

/// A fixed 64-byte HID report for the AW620M configuration interface (IF2).
///
/// The interface has no report IDs, so the 64 bytes go on the wire exactly as stored.
/// See `docs/protocol.md` §2 (Transport) and §3 (Packet framing).
public struct Packet: Sendable, Hashable {
    public static let size = 64

    public private(set) var bytes: [UInt8]

    /// An all-zero packet.
    public init() {
        bytes = Array(repeating: 0, count: Packet.size)
    }

    /// A packet whose first bytes are `prefix`; the rest is zero-padded.
    /// `prefix` must not be longer than 64 bytes.
    public init(prefix: [UInt8]) {
        precondition(prefix.count <= Packet.size, "packet prefix longer than \(Packet.size) bytes")
        bytes = prefix + Array(repeating: 0, count: Packet.size - prefix.count)
    }

    /// A packet from exactly 64 bytes. Returns nil for any other length.
    public init?(bytes: [UInt8]) {
        guard bytes.count == Packet.size else { return nil }
        self.bytes = bytes
    }

    /// Parses hex text such as `"c0 0a 09 00 00 3c"` or `"c00a09"`.
    /// Shorter input is zero-padded; longer than 64 bytes or malformed input returns nil.
    public init?(hexString: String) {
        guard let parsed = Packet.parseHex(hexString), parsed.count <= Packet.size else { return nil }
        self.init(prefix: parsed)
    }

    public subscript(index: Int) -> UInt8 {
        get { bytes[index] }
        set { bytes[index] = newValue }
    }

    /// Writes `values` starting at `offset`. Traps if the write would overflow.
    public mutating func write(_ values: [UInt8], at offset: Int) {
        precondition(offset >= 0 && offset + values.count <= Packet.size, "packet write out of range")
        bytes.replaceSubrange(offset..<(offset + values.count), with: values)
    }

    /// Writes a 16-bit value at `offset`. Byte order is decided by the protocol; see `docs/protocol.md` §6.
    public mutating func writeUInt16(_ value: UInt16, at offset: Int, littleEndian: Bool = true) {
        let low = UInt8(value & 0xFF)
        let high = UInt8(value >> 8)
        write(littleEndian ? [low, high] : [high, low], at: offset)
    }

    public func readUInt16(at offset: Int, littleEndian: Bool = true) -> UInt16 {
        let a = UInt16(bytes[offset])
        let b = UInt16(bytes[offset + 1])
        return littleEndian ? (b << 8 | a) : (a << 8 | b)
    }

    public var data: Data { Data(bytes) }

    /// Lowercase hex, space separated, all 64 bytes.
    public var hexString: String { Packet.hex(bytes) }

    /// Hex of the leading bytes up to and including the last non-zero byte (at least `minimum` bytes).
    public func shortHex(minimum: Int = 8) -> String {
        let lastNonZero = bytes.lastIndex(where: { $0 != 0 }) ?? -1
        let count = max(minimum, lastNonZero + 1)
        return Packet.hex(Array(bytes.prefix(count)))
    }

    public static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    /// Parses hex text. Accepts spaces, colons, commas and `0x` prefixes as separators.
    public static func parseHex(_ text: String) -> [UInt8]? {
        let cleaned = text
            .replacingOccurrences(of: "0x", with: " ")
            .replacingOccurrences(of: "0X", with: " ")
        let tokens = cleaned.split(whereSeparator: { " ,:\n\t".contains($0) })
        var out: [UInt8] = []
        for token in tokens {
            if token.count == 2 {
                guard let value = UInt8(token, radix: 16) else { return nil }
                out.append(value)
            } else if token.count % 2 == 0 {
                var index = token.startIndex
                while index < token.endIndex {
                    let next = token.index(index, offsetBy: 2)
                    guard let value = UInt8(token[index..<next], radix: 16) else { return nil }
                    out.append(value)
                    index = next
                }
            } else {
                return nil
            }
        }
        return out
    }
}
