import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Salting and hashing for passwords and reset codes.
///
/// Passwords are never stored in plaintext. Each player gets a random salt
/// (`Player.passwordSalt`), and `Player.password` stores a PBKDF2-SHA256 hash in the form
/// `pbkdf2-sha256$<iterations>$<hex>`. Accounts made before 2026-12 hold the older single
/// SHA-256 hex digest; those still verify, and `AccountService` upgrades them on the next login.
enum PasswordHasher {

    /// Slow on purpose, so a stolen database can't be brute-forced quickly.
    static let iterations: UInt32 = 120_000
    private static let prefix = "pbkdf2-sha256"

    /// Generates a new random, base64-encoded salt.
    static func generateSalt() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            // Extremely unlikely, but fall back to a UUID-derived salt rather than crash.
            return UUID().uuidString
        }
        return Data(bytes).base64EncodedString()
    }

    /// Hashes a password with the given salt (current format).
    static func hash(password: String, salt: String, iterations: UInt32 = PasswordHasher.iterations) -> String {
        "\(prefix)$\(iterations)$\(pbkdf2(password: password, salt: salt, iterations: iterations))"
    }

    /// Verifies a password attempt against a stored salt + hash, in either format.
    static func verify(password: String, salt: String, hash stored: String) -> Bool {
        let parts = stored.split(separator: "$")
        if parts.count == 3, parts[0] == prefix, let rounds = UInt32(parts[1]) {
            return constantTimeEqual(pbkdf2(password: password, salt: salt, iterations: rounds), String(parts[2]))
        }
        return constantTimeEqual(legacySHA256(password: password, salt: salt), stored)
    }

    /// True for hashes in the old format or with fewer rounds than today's setting.
    static func needsRehash(_ stored: String) -> Bool {
        let parts = stored.split(separator: "$")
        guard parts.count == 3, parts[0] == prefix, let rounds = UInt32(parts[1]) else { return true }
        return rounds < iterations
    }

    /// The pre-2026-12 format: SHA-256 of salt + password, hex. Kept only to verify old accounts.
    static func legacySHA256(password: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + password).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func pbkdf2(password: String, salt: String, iterations: UInt32) -> String {
        let passwordData = Array(password.utf8).map { Int8(bitPattern: $0) }
        let saltData = Array(salt.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), passwordData, passwordData.count,
            saltData, saltData.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            iterations, &derived, derived.count)
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return derived.map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}
