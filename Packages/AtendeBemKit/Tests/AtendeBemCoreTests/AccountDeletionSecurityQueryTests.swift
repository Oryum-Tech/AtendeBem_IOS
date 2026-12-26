import Foundation
import Security
import Testing
@testable import AtendeBemCore

private let securityService = "io.atendebem.tests.security-reader.synthetic"
private let securityReference = Data("synthetic-persistent-reference-A".utf8)
private let securityBytes = Data("synthetic-receipt-data".utf8)
private func securityItem(account: String = "latest", reference: Data = securityReference, data: Data? = nil,
                          service: String = securityService) -> [String: Any] {
    var item: [String: Any] = [kSecAttrService as String: service, kSecAttrAccount as String: account,
                              kSecValuePersistentRef as String: reference]
    if let data { item[kSecValueData as String] = data }
    return item
}

@Test func review10009SecurityNeverCombinesPasswordDataWithMatchAll() throws {
    var calls = 0
    let result = try AccountDeletionSecurityReader.records(service: securityService) { raw in
        let query = raw as NSDictionary
        calls += 1
        let isEnumeration = query[kSecMatchLimit as String] as? String == kSecMatchLimitAll as String
        if isEnumeration {
            #expect(query[kSecReturnData as String] == nil)
            // Extra synthetic data here makes the regression exercise the old
            // query construction without ever touching an OS keychain.
            return (errSecSuccess, [securityItem(data: securityBytes)] as CFArray)
        }
        #expect(query[kSecMatchLimit as String] as? String == kSecMatchLimitOne as String)
        #expect(query[kSecValuePersistentRef as String] as? Data == securityReference)
        #expect(query[kSecAttrService as String] as? String == securityService)
        #expect(query[kSecAttrAccount as String] as? String == "latest")
        return (errSecSuccess, securityItem(data: securityBytes) as CFDictionary)
    }
    #expect(result["latest"] == securityBytes)
    #expect(calls == 2)
}

@Test func review10009SecurityEmptyInventoryUsesNoIndividualRead() throws {
    var calls = 0
    let result = try AccountDeletionSecurityReader.records(service: securityService) { _ in
        calls += 1; return (errSecItemNotFound, nil)
    }
    #expect(result.isEmpty && calls == 1)
}

@Test func review10009SecurityInvalidServiceNeverCallsSecurity() throws {
    for service in ["", String(repeating: "x", count: 513)] {
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: service) { _ in
                Issue.record("Invalid service must not reach Security"); return (errSecSuccess, nil)
            }
        }
    }
}

@Test func review10009SecurityEnumerationRejectsOSFailuresAndUnexpectedShapes() throws {
    let replies: [(OSStatus, CFTypeRef?)] = [(errSecInteractionNotAllowed, nil), (errSecParam, nil),
        (errSecSuccess, nil), (errSecSuccess, securityBytes as CFData),
        (errSecSuccess, securityItem() as CFDictionary)]
    for reply in replies {
        var calls = 0
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: securityService) { _ in calls += 1; return reply }
        }
        #expect(calls == 1)
    }
}

@Test func review10009SecurityValidatesEveryEnumeratedIdentityBeforeReadingData() throws {
    var absentAccount = securityItem(); absentAccount[kSecAttrAccount as String] = nil
    var absentReference = securityItem(); absentReference[kSecValuePersistentRef as String] = nil
    var wrongReferenceType = securityItem(); wrongReferenceType[kSecValuePersistentRef as String] = "not-data"
    let invalidRows = [absentAccount, absentReference, wrongReferenceType,
        securityItem(service: "unrelated-service"), securityItem(account: "unrelated-account"),
        securityItem(reference: Data()), securityItem(reference: Data(repeating: 0, count: 4_097)),
        securityItem(account: "receipt:NOT-A-UUID"),
        securityItem(account: "receipt:AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")]
    for row in invalidRows {
        var calls = 0
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: securityService) { _ in
                calls += 1; return (errSecSuccess, [row] as CFArray)
            }
        }
        #expect(calls == 1)
    }
}

@Test func review10009SecurityRejectsDuplicateAccountsReferencesAndUnboundedInventory() throws {
    let account = "receipt:11111111-1111-4111-8111-111111111111"
    let invalidInventories = [
        [securityItem(), securityItem(reference: Data("another-ref".utf8))],
        [securityItem(), securityItem(account: account)],
        Array(repeating: securityItem(), count: 34)
    ]
    for entries in invalidInventories {
        var calls = 0
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: securityService) { _ in
                calls += 1; return (errSecSuccess, entries as CFArray)
            }
        }
        #expect(calls == 1)
    }
}

@Test func review10009SecurityIndividualReadsVerifyExactServiceAccountReferenceAndData() throws {
    var missingReference = securityItem(data: securityBytes); missingReference[kSecValuePersistentRef as String] = nil
    var wrongDataType = securityItem(); wrongDataType[kSecValueData as String] = "not-data"
    let invalid: [CFTypeRef?] = [nil, securityBytes as CFData, [securityItem(data: securityBytes)] as CFArray,
        securityItem(data: securityBytes, service: "other-service") as CFDictionary,
        securityItem(account: "receipt:11111111-1111-4111-8111-111111111111", data: securityBytes) as CFDictionary,
        securityItem(reference: Data("other-ref".utf8), data: securityBytes) as CFDictionary,
        missingReference as CFDictionary, wrongDataType as CFDictionary, securityItem() as CFDictionary,
        securityItem(data: Data()) as CFDictionary, securityItem(data: Data(repeating: 0, count: 4_097)) as CFDictionary]
    for reply in invalid {
        var calls = 0
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: securityService) { _ in
                calls += 1
                return calls == 1 ? (errSecSuccess, [securityItem()] as CFArray) : (errSecSuccess, reply)
            }
        }
        #expect(calls == 2)
    }
    for error in [errSecItemNotFound, errSecInteractionNotAllowed, errSecParam] {
        var calls = 0
        #expect(throws: APIError.secureStorage) {
            _ = try AccountDeletionSecurityReader.records(service: securityService) { _ in
                calls += 1
                return calls == 1 ? (errSecSuccess, [securityItem()] as CFArray) : (error, nil)
            }
        }
        #expect(calls == 2)
    }
}

@Test func review10009SecurityMaximumInventoryHasBoundedIndividualReads() throws {
    let accounts = ["latest"] + (0..<32).map { _ in "receipt:" + UUID().uuidString.lowercased() }
    let entries = accounts.enumerated().map { securityItem(account: $0.element, reference: Data("ref-\($0.offset)".utf8)) }
    var calls = 0
    let result = try AccountDeletionSecurityReader.records(service: securityService) { raw in
        let query = raw as NSDictionary
        calls += 1
        if calls == 1 {
            #expect(query[kSecReturnData as String] == nil)
            return (errSecSuccess, entries as CFArray)
        }
        #expect(query[kSecMatchLimit as String] as? String == kSecMatchLimitOne as String)
        var item = entries[calls - 2]
        item[kSecValueData as String] = securityBytes
        return (errSecSuccess, item as CFDictionary)
    }
    #expect(calls == 34 && result.count == 33)
}
