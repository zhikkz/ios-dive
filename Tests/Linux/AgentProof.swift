import Foundation

/// The same as iOS/App/AgentProof.swift, written out, because Linux has no
/// CryptoKit. Only for tests. Tests/Flight/Agent.swift holds both to known answers.
enum AgentProof {
    static func make(_ key: Data, _ message: Data) -> Data {
        var block = [UInt8](key.count > 64 ? sha(Data(key)) : Data(key))
        block += [UInt8](repeating: 0, count: 64 - block.count)
        return sha(Data(block.map { $0 ^ 0x5C }) + sha(Data(block.map { $0 ^ 0x36 }) + message))
    }
    private static let primes: [UInt64] = {
        var found = [UInt64](), next: UInt64 = 2
        while found.count < 64 {
            if !found.contains(where: { next % $0 == 0 }) { found.append(next) }
            next += 1
        }
        return found
    }()
    /// The first 32 bits after the point of a prime's square or cube root, found
    /// by halving. A root counts in parts of 2^32, so nothing gets rounded.
    private static func fraction(_ prime: UInt64, cube: Bool) -> UInt32 {
        var low: UInt64 = 0, high: UInt64 = 1 << 37
        while high - low > 1 {
            let root = (low + high) / 2, square = root.multipliedFullWidth(by: root)
            let whole = cube ? (square.high * root + square.low.multipliedFullWidth(by: root).high) >> 32 : square.high
            if whole >= prime { high = root } else { low = root }
        }
        return UInt32(truncatingIfNeeded: low)
    }
    private static let rounds = primes.map { fraction($0, cube: true) }
    private static let start = primes.prefix(8).map { fraction($0, cube: false) }
    private static func sha(_ message: Data) -> Data {
        var bytes = [UInt8](message) + [0x80]
        while bytes.count % 64 != 56 { bytes.append(0) }
        bytes += withUnsafeBytes(of: UInt64(message.count * 8).bigEndian, Array.init)
        var state = start
        func turn(_ x: UInt32, _ by: UInt32) -> UInt32 { x >> by | x << (32 - by) }
        for block in stride(from: 0, to: bytes.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<64 { w[i / 4 % 16] = w[i / 4 % 16] << 8 | UInt32(bytes[block + i]) }
            for i in 16..<64 {
                let a = w[i - 15], b = w[i - 2]
                let s0: UInt32 = turn(a, 7) ^ turn(a, 18) ^ (a >> 3)
                let s1: UInt32 = turn(b, 17) ^ turn(b, 19) ^ (b >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var v = state
            for i in 0..<64 {
                let s1: UInt32 = turn(v[4], 6) ^ turn(v[4], 11) ^ turn(v[4], 25)
                let pick: UInt32 = (v[4] & v[5]) ^ (~v[4] & v[6])
                let one: UInt32 = v[7] &+ s1 &+ pick &+ rounds[i] &+ w[i]
                let s0: UInt32 = turn(v[0], 2) ^ turn(v[0], 13) ^ turn(v[0], 22)
                let most: UInt32 = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2])
                v = [one &+ s0 &+ most, v[0], v[1], v[2], v[3] &+ one, v[4], v[5], v[6]]
            }
            for i in 0..<8 { state[i] = state[i] &+ v[i] }
        }
        return Data(state.flatMap { word in withUnsafeBytes(of: word.bigEndian, Array.init) })
    }
}
