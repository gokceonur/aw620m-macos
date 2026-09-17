import Testing
@testable import AW620MKit

@Suite struct DeviceInformationTests {
    @Test func parsesDecompiledLayout() {
        var bytes = Packet(prefix: [0xC0, 0x00, 0x3c, 0x00]).bytes
        bytes[4...7] = [0x01, 0x02, 0x03, 0x0A]         // firmware 1.2.3.A
        bytes[8] = 0x2D; bytes[9] = 0x30                // product id 0x302D
        bytes[10] = 1                                   // profile 1
        bytes[11] = 1                                   // 500 Hz
        bytes[13] = 2                                   // active stage 3
        let dpis = [800, 1600, 3200, 6400, 26000]
        for (i, dpi) in dpis.enumerated() {
            let units = dpi / 100
            bytes[14 + i * 2] = UInt8(units & 0xFF)
            bytes[15 + i * 2] = UInt8(units >> 8)
        }
        bytes[24] = 2
        bytes[25...28] = [0x00, 0x01, 0x00, 0x05]
        bytes[29...32] = [0x00, 0x02, 0x00, 0x07]
        bytes[34] = 1
        let info = DeviceInformation.parse(bytes)
        #expect(info?.firmwareVersion == "1.2.3.A")
        #expect(info?.productID == 0x302D)
        #expect(info?.currentProfile == 1)
        #expect(info?.pollingRate == .hz500)
        #expect(info?.dpi.values == dpis)
        #expect(info?.dpi.activeIndex == 2)
        #expect(info?.liftOffDistance == 2)
        #expect(info?.rfMouseFirmwareVersion == "0.1.0.5")
        #expect(info?.rfDongleFirmwareVersion == "0.2.0.7")
        #expect(info?.isEnduranceMode == true)
        #expect(info?.isMotionDetection == false)
    }

    @Test func buttonMapReadsFunctionCodes() {
        var bytes = Packet(prefix: [0xC0, 0x02, 0x00, 0x00]).bytes
        bytes[4] = 255; bytes[5] = 255; bytes[6] = 255; bytes[7] = 64; bytes[8] = 66
        let map = ButtonMap.parse(bytes)
        #expect(map?.functionCode(for: .left) == 255)
        #expect(map?.functionCode(for: .side1) == 64)
        #expect(map?.functionCode(for: .side2) == 66)
        #expect(ButtonAction.from(functionCode: 66) == .dpiUp)
        #expect(ButtonAction.from(functionCode: 64, redefinedKey: 4) == .mouse(.back))
        #expect(ButtonAction.from(functionCode: 7) == nil)
    }

    @Test func rejectsFailedReply() {
        var bytes = Packet(prefix: [0xC0, 0x00, 0x3c, 0x00]).bytes
        bytes[5] = 0xFA
        #expect(DeviceInformation.parse(bytes) == nil)
    }
}
