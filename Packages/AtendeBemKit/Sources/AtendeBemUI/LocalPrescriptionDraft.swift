import AtendeBemCore
import CryptoKit
import Foundation

/// Patient/author/clinic-scoped, protected local draft; never synced or backed up.
/// A write in flight is persisted before the network call to prevent duplicate creation
/// following a termination or an unconfirmed response.
struct LocalPrescriptionDraft: Codable {
    let id: UUID
    var type: String
    var items: [PrescriptionItem]
    var medicine: String
    var dosage: String
    var quantity: String
    var guidance: String
    var originID: String?
    var presentation: MedicineMatch?
    var unitDose: String
    var administrations: String
    var durationDays: String
    var pendingSubmission: Bool
    var savedAt: Date
}

enum ProtectedPrescriptionDraftStore {
    static func url(clinic: String, author: String, patient: String) throws -> URL {
        #if os(iOS)
        let key = try JSONEncoder().encode([clinic, author, patient])
        let digest = SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("ProtectedPrescriptionDrafts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var excluded = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
        return directory.appendingPathComponent(digest + ".json")
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
    static func read(_ url: URL) throws -> LocalPrescriptionDraft? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(LocalPrescriptionDraft.self, from: Data(contentsOf: url))
    }
    static func save(_ value: LocalPrescriptionDraft, at url: URL) throws {
        #if os(iOS)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
    static func clear(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
