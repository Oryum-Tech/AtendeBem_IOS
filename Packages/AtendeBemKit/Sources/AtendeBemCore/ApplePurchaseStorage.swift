import Foundation
import Security

/// Retains intent identifiers only. StoreKit retains the signed transaction.
public struct ApplePurchaseStorage: Sendable {
    private struct Pending: Codable, Sendable { let ownerID: String; let purchase: ApplePurchaseContext }
    private let service: String
    public init(service: String = "io.atendebem.apple-purchase-intents", environment: RuntimeEnvironment = .production) {
        self.service = environment.keychainService(service)
    }
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "pending"]
    }
    public func save(ownerID: String, purchase: ApplePurchaseContext) throws {
        var values = try all()
        values.removeAll { $0.ownerID == ownerID && $0.purchase.clinicaId == purchase.clinicaId && $0.purchase.produtoId == purchase.produtoId }
        guard values.count < 20 else { throw APIError.secureStorage }
        values.append(Pending(ownerID: ownerID, purchase: purchase))
        try write(values)
    }
    public func find(ownerID: String, clinicID: String, productID: String, accountToken: UUID?) throws -> ApplePurchaseContext? {
        try all().first {
            $0.ownerID == ownerID && $0.purchase.clinicaId == clinicID && $0.purchase.produtoId == productID
                && $0.purchase.appAccountToken == accountToken
        }?.purchase
    }
    public func remove(_ id: UUID) throws {
        var values = try all()
        values.removeAll { $0.purchase.contextoId == id }
        try write(values)
    }
    private func all() throws -> [Pending] {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &value)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = value as? Data,
              let decoded = try? JSONDecoder().decode([Pending].self, from: data) else { throw APIError.secureStorage }
        return decoded
    }
    private func write(_ values: [Pending]) throws {
        let attributes = [kSecValueData as String: try JSONEncoder().encode(values),
                          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String: Any]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            attributes.forEach { item[$0.key] = $0.value }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw APIError.secureStorage }
        } else if status != errSecSuccess { throw APIError.secureStorage }
    }
}
