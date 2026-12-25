import CryptoKit
import Foundation
import Security

/// The owner's face numbers: one averaged embedding per head angle.
struct KnownFace: Equatable, Sendable {
    /// The lowest choice stays well above what different people score.
    static let strictnessRange = 0.45...0.9
    static let defaultStrictness = 0.55

    let angles: [Embedding]
    /// The score a face needs. Kept in the encrypted file, so it can't be
    /// lowered by editing the app's normal settings.
    private(set) var strictness = defaultStrictness

    mutating func setStrictness(_ value: Double) {
        strictness = min(max(value, Self.strictnessRange.lowerBound), Self.strictnessRange.upperBound)
    }

    /// How alike a new face is, using the closest remembered angle.
    func score(_ face: Embedding) -> Double {
        angles.map { $0.similarity(to: face) }.max() ?? -1
    }
}

/// Keeps the face numbers in an encrypted file (AES-GCM). The key lives in the
/// Keychain and never touches the file. No pictures are stored.
struct FaceMemory: Sendable {
    enum MemoryError: Error { case keychain(OSStatus), damaged }

    let file: URL
    let service: String

    static let standard = FaceMemory(
        file: URL.applicationSupportDirectory.appending(path: "FacePeek/face.bin"),
        service: "com.facepeek.app.face-key"
    )

    private struct Contents: Codable {
        let angles: [[Float]]
        let strictness: Double
    }

    private struct Envelope: Codable {
        /// Names the Keychain key. Every enrollment makes a new one, because
        /// macOS won't let a rebuilt app replace a key made by an older build.
        let keyID: String
        let sealed: Data
    }

    /// Without this macOS would ask for the Mac password after an app update.
    /// Instead loading simply fails and we ask to learn the face again.
    static func neverAskForPassword() {
        SecKeychainSetUserInteractionAllowed(false)
    }

    var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    func save(_ face: KnownFace) throws {
        let oldKey = try? envelope().keyID
        let key = SymmetricKey(size: .bits256)
        let keyID = UUID().uuidString
        let plain = try JSONEncoder().encode(Contents(angles: face.angles.map(\.values), strictness: face.strictness))
        guard let sealed = try AES.GCM.seal(plain, using: key).combined else { throw MemoryError.damaged }

        var item = query(keyID)
        item[kSecValueData] = key.withUnsafeBytes { Data($0) }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw MemoryError.keychain(status) }

        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Envelope(keyID: keyID, sealed: sealed)).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        if let oldKey { SecItemDelete(query(oldKey) as CFDictionary) }
    }

    func load() throws -> KnownFace {
        let envelope = try envelope()
        var item = query(envelope.keyID)
        item[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &found)
        guard status == errSecSuccess, let key = found as? Data else { throw MemoryError.keychain(status) }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: envelope.sealed), using: SymmetricKey(data: key))
        let contents = try JSONDecoder().decode(Contents.self, from: plain)
        let values = contents.angles
        guard !values.isEmpty, values.allSatisfy({ $0.count == values[0].count }) else { throw MemoryError.damaged }
        var face = KnownFace(angles: values.map(Embedding.init))
        face.setStrictness(contents.strictness)
        return face
    }

    func forget() {
        if let keyID = try? envelope().keyID { SecItemDelete(query(keyID) as CFDictionary) }
        try? FileManager.default.removeItem(at: file)
    }

    private func envelope() throws -> Envelope {
        try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: file))
    }

    private func query(_ keyID: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: keyID]
    }
}
