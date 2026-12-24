import CryptoKit
import Foundation

/// HMAC with SHA-256, which proves who wrote a message and that nobody changed it.
enum AgentProof {
    static func make(_ key: Data, _ message: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }
}
