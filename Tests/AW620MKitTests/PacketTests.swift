import Testing
@testable import AW620MKit

@Suite struct PacketTests {
    @Test func zeroPacketIs64Bytes() {
        let packet = Packet()
        #expect(packet.bytes.count == 64)
        #expect(packet.bytes.allSatisfy { $0 == 0 })
    }

    @Test func prefixIsZeroPadded() {
        let packet = Packet(prefix: [0xC0, 0x0A])
        #expect(packet[0] == 0xC0)
        #expect(packet[1] == 0x0A)
        #expect(packet[2] == 0)
        #expect(packet.bytes.count == 64)
    }

    @Test func hexRoundTrip() {
        let packet = Packet(hexString: "40 06 0c 00 01 01 08 00")!
        #expect(packet.shortHex() == "40 06 0c 00 01 01 08 00")
        #expect(Packet(hexString: packet.hexString) == packet)
    }

    @Test func hexParsingAcceptsSeveralForms() {
        #expect(Packet.parseHex("c00a") == [0xC0, 0x0A])
        #expect(Packet.parseHex("0xc0,0x0a") == [0xC0, 0x0A])
        #expect(Packet.parseHex("c0:0a") == [0xC0, 0x0A])
        #expect(Packet.parseHex("zz") == nil)
        #expect(Packet.parseHex("abc") == nil)
        #expect(Packet(hexString: String(repeating: "00 ", count: 65)) == nil)
    }

    @Test func uint16LittleEndian() {
        var packet = Packet()
        packet.writeUInt16(0x0104, at: 6)
        #expect(packet[6] == 0x04)
        #expect(packet[7] == 0x01)
        #expect(packet.readUInt16(at: 6) == 0x0104)
        packet.writeUInt16(0x0104, at: 8, littleEndian: false)
        #expect(packet[8] == 0x01)
        #expect(packet[9] == 0x04)
    }

    @Test func exactBytesInitializer() {
        #expect(Packet(bytes: Array(repeating: 1, count: 63)) == nil)
        #expect(Packet(bytes: Array(repeating: 1, count: 64)) != nil)
    }
}
