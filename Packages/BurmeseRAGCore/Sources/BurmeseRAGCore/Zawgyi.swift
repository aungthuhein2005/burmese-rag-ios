import Foundation

/// Port of Google's myanmar-tools Zawgyi detector (Apache 2.0).
/// A two-character Markov model scores how likely text is Zawgyi rather than Unicode.
public struct ZawgyiDetector: Sendable {
    public static let shared = ZawgyiDetector()

    private let states: [UInt32: Int]
    private let params: [Float]
    private let size: Int

    init() {
        let url = Bundle.module.url(forResource: "zawgyiUnicodeModel", withExtension: "dat")!
        var reader = Reader(data: [UInt8](try! Data(contentsOf: url)))
        precondition(reader.ascii(8) == "UZMODEL ")
        let version = reader.int32()
        let ssv = version == 2 ? reader.int32() : 0
        precondition(reader.ascii(8) == "BMARKOV ")
        _ = reader.int32()

        var ranges: [ClosedRange<UInt32>] = [0x1000...0x103F, 0x104A...0x109F, 0xAA60...0xAA7F, 0xA9E0...0xA9FF]
        if ssv == 0 { ranges.append(0x2000...0x200B) }
        var states: [UInt32: Int] = [:]
        for (i, value) in ranges.flatMap({ Array($0) }).sorted().enumerated() { states[value] = i + 1 }

        let size = Int(reader.int16())
        var params = [Float](repeating: 0, count: size * size)
        for i in 0..<size {
            let count = Int(reader.int16())
            guard count != 0 else { continue }
            let fallback = reader.float32()
            for j in 0..<size { params[i * size + j] = fallback }
            for _ in 0..<count {
                let index = Int(reader.int16())
                params[i * size + index] = reader.float32()
            }
        }
        params[0] = .nan // foreign-to-foreign pairs carry no information
        self.states = states
        self.params = params
        self.size = size
    }

    /// 0...1. Returns 0 for text with no Myanmar characters.
    public func probability(_ text: String) -> Double {
        var previous = 0
        var total = 0.0
        var informative = false
        func add(_ next: Int) {
            let value = params[previous * size + next]
            if !value.isNaN { total += Double(value); informative = true }
            previous = next
        }
        for scalar in text.unicodeScalars { add(states[scalar.value] ?? 0) }
        add(0)
        guard informative else { return 0 }
        if total >= 0 {
            let z = exp(-total)
            return z / (z + 1)
        }
        return 1 / (1 + exp(total))
    }

    private struct Reader {
        let data: [UInt8]
        var offset = 0
        mutating func bytes(_ n: Int) -> ArraySlice<UInt8> {
            defer { offset += n }
            return data[offset..<offset + n]
        }
        mutating func unsigned(_ n: Int) -> UInt32 { bytes(n).reduce(0) { $0 << 8 | UInt32($1) } }
        mutating func ascii(_ n: Int) -> String { String(decoding: bytes(n), as: UTF8.self) }
        mutating func int16() -> Int16 { Int16(bitPattern: UInt16(unsigned(2))) }
        mutating func int32() -> Int32 { Int32(bitPattern: unsigned(4)) }
        mutating func float32() -> Float { Float(bitPattern: unsigned(4)) }
    }
}
