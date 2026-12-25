import Foundation
import CryptoKit
import Security
import AtendeBemCore

struct LocalPrescription: Codable {
    var type: String
    var items: [PrescriptionItem]
    var medicine, dosage, quantity, guidance: String
    // Opcionais para abrir rascunhos salvos por versões que não tinham estes campos.
    var concentration: String? = nil
    var form: String? = nil
    var saved = Date()
    var empty: Bool {
        items.isEmpty && medicine.isEmpty && (concentration ?? "").isEmpty && (form ?? "").isEmpty && dosage.isEmpty && quantity.isEmpty && guidance.isEmpty && type == "comum"
    }
    // Never persist an allergy clearance, signature, justification or review decision.
    static func account(_ env: String, _ clinic: String, _ user: String, _ patient: String) -> String {
        let scope = [env, clinic, user, patient].map { "\($0.utf8.count)#\($0)" }.joined()
        return Data(SHA256.hash(data: Data(scope.utf8))).base64EncodedString()
    }
    static func query(_ account: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"io.atendebem.app.rx.local.v1",
         kSecAttrAccount as String:account, kSecAttrSynchronizable as String:false]
    }
    static func read(_ account: String) throws -> Self? {
        var request = query(account)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(request as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let data = result as? Data else { throw CocoaError(.fileReadUnknown) }
        let value = try JSONDecoder().decode(Self.self, from:data)
        guard (0...86400).contains(-value.saved.timeIntervalSinceNow) else {
            try remove(account)
            return nil
        }
        return value
    }
    static func remove(_ account: String) throws {
        let code = SecItemDelete(query(account) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw CocoaError(.fileWriteUnknown) }
    }
    func store(_ account: String) throws {
        if empty { try Self.remove(account); return }
        let data = try JSONEncoder().encode(self)
        let request = Self.query(account)
        let changes = [kSecValueData as String:data]
        var code = SecItemUpdate(request as CFDictionary, changes as CFDictionary)
        if code == errSecItemNotFound {
            var add = request
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecValueData as String] = data
            code = SecItemAdd(add as CFDictionary,nil)
        }
        guard code == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
    }
}
