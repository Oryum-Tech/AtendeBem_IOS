import Foundation
import Security

public struct OwnAccount: Decodable, Sendable {
    public struct Membership: Decodable, Sendable, Identifiable {
        public let id: String
        public let nome: String
        public let papeis: [String]
        public var clinic: Clinic { Clinic(clinicaId: id, nome: nome, papeis: papeis) }
    }
    public let id: String
    public let nome: String
    public let email: String
    public let estadoConta: String
    public let clinicas: [Membership]

    public func validate() throws {
        guard !id.isEmpty, !email.isEmpty, estadoConta == "ativo",
              Set(clinicas.map(\.id)).count == clinicas.count,
              clinicas.allSatisfy({ !$0.id.isEmpty && !$0.nome.isEmpty }) else { throw APIError.invalidResponse }
    }
    public func profile(clinicID: String?) -> User {
        User(id: id, nome: nome, email: email, papeis: clinicas.first { $0.id == clinicID }?.papeis ?? [],
             recursos: nil, deveTrocarSenha: nil, trocaSenhaObrigatoria: nil)
    }
}

public enum AccountDeletionPurpose: String, Codable, Sendable {
    case request = "solicitar-exclusao", cancel = "cancelar-exclusao"
}

public struct AccountDeletionChallenge: Decodable, Sendable {
    public let desafioId: UUID
    public let nonce: String
    public let nonceApple: String
    public let expiraEm: String
    public let requerApple: Bool
    public let mfaHabilitado: Bool
    public func validate(now: Date = .now) throws {
        guard !nonce.isEmpty, nonceApple.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil, let expiry = accountDate(expiraEm), expiry > now else {
            throw APIError.invalidResponse
        }
    }
}

public struct AccountDeletionProof: Decodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let prova: String
    public let finalidade: AccountDeletionPurpose
    public let intencao: UUID
    public let expiraEm: String
    public let acompanhamento: AccountDeletionPreparedReceipt?
    public var description: String { "AccountDeletionProof(redacted)" }
    public var debugDescription: String { description }
    public func validate(purpose: AccountDeletionPurpose, intention: UUID, now: Date = .now) throws {
        guard finalidade == purpose, intencao == intention, (40...128).contains(prova.utf8.count),
              let expiry = accountDate(expiraEm), expiry > now else { throw APIError.invalidResponse }
    }
}

/// Read-only receipt prepared by the service after reauthentication, before any deletion.
/// It cannot authorize a deletion or replace its single-use proof.
public struct AccountDeletionPreparedReceipt: Decodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let id: UUID
    public let token: String
    public var description: String { "AccountDeletionPreparedReceipt(redacted)" }
    public var debugDescription: String { description }
    public func validate() throws {
        guard AccountDeletionSubmission.validToken(token),
              token.lowercased().contains(id.uuidString.lowercased()) else { throw APIError.invalidResponse }
    }
}

public struct AccountDeletionReceipt: Codable, Sendable, Equatable, Identifiable {
    public enum State: String, Codable, Sendable {
        case received = "recebida", verificationRequired = "verificacao_necessaria"
        case processing = "em_processamento", partialFailure = "erro_parcial"
        case completed = "concluida", cancelled = "cancelada"
    }
    public let id: UUID
    public let estado: State
    public let versao: Int
    public let solicitadoEm: String
    public let atualizadoEm: String
    public let podeCancelar: Bool
    public let mensagem: String
    public let retencoes: [String]
    public let pendenciaCodigo: String?

    public func validate(expectedID: UUID? = nil) throws {
        guard expectedID == nil || expectedID == id, versao > 0,
              let start = accountDate(solicitadoEm), let updated = accountDate(atualizadoEm), updated >= start,
              !podeCancelar || [.received, .verificationRequired].contains(estado),
              !mensagem.isEmpty else { throw APIError.invalidResponse }
    }
}

public struct AccountDeletionSubmission: Decodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let recibo: AccountDeletionReceipt
    public let reciboToken: String
    public let repetida: Bool
    public var description: String { "AccountDeletionSubmission(redacted)" }
    public var debugDescription: String { description }
    public func validate() throws {
        try recibo.validate()
        guard Self.validToken(reciboToken), reciboToken.lowercased().contains(recibo.id.uuidString.lowercased()) else { throw APIError.invalidResponse }
    }
    public static func validToken(_ token: String) -> Bool {
        token.range(of: #"^rct_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_[0-9a-f]{64}$"#, options: .regularExpression) != nil
    }
}

public struct AccountDeletionStatus: Decodable, Sendable { public let recibo: AccountDeletionReceipt? }
struct AccountDeletionChallengeRequest: Encodable, Sendable {
    let finalidade: AccountDeletionPurpose
    let intencao: UUID
    enum CodingKeys: String, CodingKey { case finalidade, intencao }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(finalidade, forKey: .finalidade)
        try values.encode(intencao.uuidString.lowercased(), forKey: .intencao)
    }
}
struct AccountDeletionPasswordRequest: Encodable, Sendable {
    let desafioId: UUID
    let metodo = "senha"
    let senha: String
    let codigoMfa: String?
    enum CodingKeys: String, CodingKey { case desafioId, metodo, senha, codigoMfa }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(desafioId.uuidString.lowercased(), forKey: .desafioId)
        try values.encode(metodo, forKey: .metodo)
        try values.encode(senha, forKey: .senha)
        try values.encodeIfPresent(codigoMfa, forKey: .codigoMfa)
    }
}
struct AccountDeletionAppleRequest: Encodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let desafioId: UUID
    let metodo = "social"
    let provedor = "apple"
    let credencial: String
    let codigoApple: String
    let codigoMfa: String?
    var description: String { "AccountDeletionAppleRequest(redacted)" }
    var debugDescription: String { description }
    enum CodingKeys: String, CodingKey { case desafioId, metodo, provedor, credencial, codigoApple, codigoMfa }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(desafioId.uuidString.lowercased(), forKey: .desafioId)
        try values.encode(metodo, forKey: .metodo)
        try values.encode(provedor, forKey: .provedor)
        try values.encode(credencial, forKey: .credencial)
        try values.encode(codigoApple, forKey: .codigoApple)
        try values.encodeIfPresent(codigoMfa, forKey: .codigoMfa)
    }
}
struct AccountDeletionRequest: Encodable, Sendable {
    let confirmarExclusao = true
    let intencao: UUID
    let prova: String
    let acompanhamentoId: UUID?
    enum CodingKeys: String, CodingKey { case confirmarExclusao, intencao, prova, acompanhamentoId }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(confirmarExclusao, forKey: .confirmarExclusao)
        try values.encode(intencao.uuidString.lowercased(), forKey: .intencao)
        try values.encode(prova, forKey: .prova)
        try values.encodeIfPresent(acompanhamentoId?.uuidString.lowercased(), forKey: .acompanhamentoId)
    }
}
struct AccountDeletionCancelRequest: Encodable, Sendable {
    let confirmarCancelamento = true
    let prova: String
    let versao: Int
}

/// The opaque receipt can outlive the revoked login. It is stored only in this
/// device's unlocked Keychain, never in a URL, preference, log or analytics event.
public protocol AccountDeletionReceiptStore: Sendable {
    var environment: RuntimeEnvironment { get }
    func prepare(_ receipt: AccountDeletionPreparedReceipt, ownerID: String, intention: UUID) throws -> AccountDeletionReceiptStorage.Reservation
    func all() throws -> [AccountDeletionReceiptStorage.Saved]
    func recordOutcome(_ saved: AccountDeletionReceiptStorage.Saved, outcome: AccountDeletionReceiptStorage.LocalOutcome) throws -> AccountDeletionReceiptStorage.Saved
    func associateLegacy(_ saved: AccountDeletionReceiptStorage.Saved, ownerID: String, confirmedReceiptID: UUID) throws -> AccountDeletionReceiptStorage.Saved
}

/// Security adapter keeps OS failures testable without using a person's Keychain.
protocol AccountDeletionKeychain: Sendable {
    func records(service: String) throws -> [String: Data]
    func add(service: String, account: String, data: Data) throws
    func update(service: String, account: String, data: Data) throws
    func delete(service: String, account: String, matching data: Data) throws
}

/// Internal synchronous hook for construction and validation of Security reads.
/// References remain in memory and never become receipt metadata or diagnostics.
enum AccountDeletionSecurityReader {
    static func records(service: String, copyMatching: (CFDictionary) -> (OSStatus, CFTypeRef?)) throws -> [String: Data] {
        guard !service.isEmpty, service.utf8.count <= 512 else { throw APIError.secureStorage }
        // Password data and MatchLimitAll are not a supported combination.
        // Enumerate only attributes and opaque references, then read one item.
        let enumeration: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecReturnAttributes as String: true,
            kSecReturnPersistentRef as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        let (status, result) = copyMatching(enumeration as CFDictionary)
        if status == errSecItemNotFound { return [:] }
        guard status == errSecSuccess, let entries = result as? [[String: Any]], entries.count <= 33 else { throw APIError.secureStorage }
        var identified: [(account: String, reference: Data)] = []
        var accounts = Set<String>(), references = Set<Data>()
        for entry in entries {
            guard entry[kSecAttrService as String] as? String == service,
                  let account = entry[kSecAttrAccount as String] as? String, validAccount(account),
                  let reference = entry[kSecValuePersistentRef as String] as? Data,
                  !reference.isEmpty, reference.count <= 4_096,
                  accounts.insert(account).inserted, references.insert(reference).inserted else { throw APIError.secureStorage }
            identified.append((account, reference))
        }
        var records: [String: Data] = [:]
        for item in identified {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service, kSecAttrAccount as String: item.account,
                kSecValuePersistentRef as String: item.reference, kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnAttributes as String: true, kSecReturnPersistentRef as String: true,
                kSecReturnData as String: true]
            let (readStatus, readResult) = copyMatching(query as CFDictionary)
            guard readStatus == errSecSuccess, let current = readResult as? [String: Any],
                  current[kSecAttrService as String] as? String == service,
                  current[kSecAttrAccount as String] as? String == item.account,
                  current[kSecValuePersistentRef as String] as? Data == item.reference,
                  let data = current[kSecValueData as String] as? Data,
                  !data.isEmpty, data.count <= 4_096 else { throw APIError.secureStorage }
            records[item.account] = data
        }
        return records
    }
    private static func validAccount(_ value: String) -> Bool {
        if value == "latest" { return true }
        guard value.hasPrefix("receipt:"), let id = UUID(uuidString: String(value.dropFirst(8))) else { return false }
        return value == "receipt:" + id.uuidString.lowercased()
    }
}

private struct SystemAccountDeletionKeychain: AccountDeletionKeychain {
    private func query(service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }
    func records(service: String) throws -> [String: Data] {
        try AccountDeletionSecurityReader.records(service: service) { query in
            var result: CFTypeRef?
            return (SecItemCopyMatching(query, &result), result)
        }
    }
    func add(service: String, account: String, data: Data) throws {
        var attributes = query(service: service)
        attributes[kSecAttrAccount as String] = account
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw APIError.secureStorage }
    }
    func update(service: String, account: String, data: Data) throws {
        var attributes = query(service: service)
        attributes[kSecAttrAccount as String] = account
        guard SecItemUpdate(attributes as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess else { throw APIError.secureStorage }
    }
    func delete(service: String, account: String, matching data: Data) throws {
        var attributes = query(service: service)
        attributes[kSecAttrAccount as String] = account
        var read = attributes
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var current: CFTypeRef?
        guard SecItemCopyMatching(read as CFDictionary, &current) == errSecSuccess,
              let currentData = current as? Data, currentData == data else { throw APIError.secureStorage }
        guard SecItemDelete(attributes as CFDictionary) == errSecSuccess else { throw APIError.secureStorage }
    }
}

public enum AccountDeletionStorageFailure: Error, LocalizedError, Sendable {
    case capacity, identityConflict
    public var errorDescription: String? {
        switch self {
        case .capacity: "Este aparelho já guarda o limite de protocolos de exclusão. Revise os protocolos e remova somente os acompanhamentos locais que não desejar manter. Nenhum novo pedido foi enviado e nenhum protocolo foi removido automaticamente."
        case .identityConflict: "Não foi possível guardar um novo protocolo com segurança. Os protocolos existentes foram preservados."
        }
    }
}

public struct AccountDeletionReceiptStorage: AccountDeletionReceiptStore, Sendable {
    public enum LocalOutcome: String, Codable, Sendable { case prepared, accepted, uncertain, conflict, rejected }
    public struct Saved: Codable, Sendable, Identifiable, CustomStringConvertible, CustomDebugStringConvertible {
        public let receiptID: UUID
        public let token: String
        public let environment: RuntimeEnvironment
        /// From the authenticated own-account response; never inferred from a token.
        public let ownerID: String?
        public let intention: UUID?
        public let createdAt: Date?
        public let outcome: LocalOutcome
        public var id: String { environment.rawValue + ":" + receiptID.uuidString.lowercased() }
        public var description: String { "AccountDeletionReceiptStorage.Saved(redacted)" }
        public var debugDescription: String { description }
        var account: String { "receipt:" + receiptID.uuidString.lowercased() }

        public init(id: UUID, token: String, environment: RuntimeEnvironment = .production,
                    ownerID: String? = nil, intention: UUID? = nil, createdAt: Date? = nil, outcome: LocalOutcome = .prepared) {
            self.receiptID = id; self.token = token; self.environment = environment
            self.ownerID = ownerID; self.intention = intention; self.createdAt = createdAt; self.outcome = outcome
        }
        private enum CodingKeys: String, CodingKey { case receiptID = "id", token, environment, ownerID, intention, createdAt, outcome }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            receiptID = try values.decode(UUID.self, forKey: .receiptID)
            token = try values.decode(String.self, forKey: .token)
            environment = try values.decodeIfPresent(RuntimeEnvironment.self, forKey: .environment) ?? .production
            ownerID = try values.decodeIfPresent(String.self, forKey: .ownerID)
            intention = try values.decodeIfPresent(UUID.self, forKey: .intention)
            createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt)
            outcome = try values.decodeIfPresent(LocalOutcome.self, forKey: .outcome) ?? .prepared
        }
        func replacing(ownerID: String? = nil, outcome: LocalOutcome? = nil) -> Saved {
            Saved(id: receiptID, token: token, environment: environment, ownerID: ownerID ?? self.ownerID,
                  intention: intention, createdAt: createdAt, outcome: outcome ?? self.outcome)
        }
        func validate(environment: RuntimeEnvironment) throws {
            guard self.environment == environment, AccountDeletionSubmission.validToken(token),
                  token.hasPrefix("rct_" + receiptID.uuidString.lowercased() + "_"),
                  ownerID == nil || Self.validOwner(ownerID!),
                  createdAt == nil || createdAt!.timeIntervalSince1970.isFinite else { throw APIError.secureStorage }
        }
        static func validOwner(_ id: String) -> Bool {
            !id.isEmpty && id.utf8.count <= 128 && id == id.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    public struct Reservation: Sendable {
        public let saved: Saved
        /// False for an already durable intention. Reopening a screen never replays its POST.
        public let maySubmit: Bool
    }
    private static let lock = NSLock()
    private static let limit = 32
    private let service: String
    private let keychain: any AccountDeletionKeychain
    public let environment: RuntimeEnvironment
    public init(service: String = "io.atendebem.account-deletion-receipt", environment: RuntimeEnvironment = .production) {
        self.init(service: service, environment: environment, keychain: SystemAccountDeletionKeychain())
    }
    init(service: String = "io.atendebem.account-deletion-receipt", environment: RuntimeEnvironment = .production, keychain: any AccountDeletionKeychain) {
        self.environment = environment; self.service = environment.keychainService(service); self.keychain = keychain
    }
    public func all() throws -> [Saved] { try Self.lock.withLock { try readAndMigrate() } }
    /// Kept for callers restoring the former single-receipt interface.
    public func load() throws -> Saved? { try all().first }

    private func decode(_ data: Data) throws -> Saved {
        guard data.count <= 4_096, let saved = try? JSONDecoder().decode(Saved.self, from: data) else { throw APIError.secureStorage }
        try saved.validate(environment: environment)
        return saved
    }
    /// Copies legacy `latest` without deleting or overwriting it. A conflicting
    /// token is an error, not permission to discard either credential.
    private func readAndMigrate() throws -> [Saved] {
        let records = try keychain.records(service: service)
        guard records.keys.filter({ $0.hasPrefix("receipt:") }).count <= Self.limit else { throw AccountDeletionStorageFailure.capacity }
        var saved: [String: Saved] = [:]
        for (account, data) in records where account.hasPrefix("receipt:") {
            let value = try decode(data)
            guard value.account == account else { throw APIError.secureStorage }
            saved[account] = value
        }
        guard saved.count <= Self.limit else { throw AccountDeletionStorageFailure.capacity }
        if let legacyData = records["latest"] {
            let legacy = try decode(legacyData)
            if let current = saved[legacy.account] {
                guard current.token == legacy.token,
                      legacy.ownerID == nil || current.ownerID == legacy.ownerID else { throw AccountDeletionStorageFailure.identityConflict }
            } else {
                // A full v2 inventory must still expose the extra legacy item
                // for explicit local management. Copy only when capacity permits.
                if saved.count < Self.limit {
                    try keychain.add(service: service, account: legacy.account, data: JSONEncoder().encode(legacy))
                }
                saved[legacy.account] = legacy
            }
        }
        return saved.values.sorted {
            let left = $0.createdAt ?? .distantPast, right = $1.createdAt ?? .distantPast
            return left == right ? $0.id < $1.id : left > right
        }
    }
    public func prepare(_ receipt: AccountDeletionPreparedReceipt, ownerID: String, intention: UUID) throws -> Reservation {
        try receipt.validate()
        guard Saved.validOwner(ownerID) else { throw APIError.invalidResponse }
        return try Self.lock.withLock {
            let existing = try readAndMigrate()
            if let current = existing.first(where: { $0.receiptID == receipt.id }) {
                guard current.token == receipt.token, current.ownerID == ownerID, current.intention == intention else {
                    throw AccountDeletionStorageFailure.identityConflict
                }
                return Reservation(saved: current, maySubmit: false)
            }
            guard !existing.contains(where: { $0.ownerID == ownerID && $0.intention == intention }) else {
                throw AccountDeletionStorageFailure.identityConflict
            }
            guard existing.count < Self.limit else { throw AccountDeletionStorageFailure.capacity }
            let saved = Saved(id: receipt.id, token: receipt.token, environment: environment,
                              ownerID: ownerID, intention: intention, createdAt: .now)
            try keychain.add(service: service, account: saved.account, data: JSONEncoder().encode(saved))
            return Reservation(saved: saved, maySubmit: true)
        }
    }
    public func recordOutcome(_ saved: Saved, outcome: LocalOutcome) throws -> Saved {
        try Self.lock.withLock {
            let current = try matching(saved)
            let next = current.replacing(outcome: outcome)
            try keychain.update(service: service, account: next.account, data: JSONEncoder().encode(next))
            return next
        }
    }
    /// The caller must have just validated the exact receipt ID using the
    /// authenticated own-status route in the same unchanged session context.
    public func associateLegacy(_ saved: Saved, ownerID: String, confirmedReceiptID: UUID) throws -> Saved {
        guard Saved.validOwner(ownerID), saved.receiptID == confirmedReceiptID else { throw APIError.invalidResponse }
        return try Self.lock.withLock {
            let current = try matching(saved)
            guard current.ownerID == nil || current.ownerID == ownerID else { throw AccountDeletionStorageFailure.identityConflict }
            let next = current.replacing(ownerID: ownerID)
            try keychain.update(service: service, account: next.account, data: JSONEncoder().encode(next))
            return next
        }
    }
    /// Called only after an explicit local-removal confirmation. This removes
    /// one tracking credential, never the account or a request on the service.
    public func removeFromDevice(_ saved: Saved) throws {
        guard saved.environment == environment else { throw APIError.contextChanged }
        try saved.validate(environment: environment)
        try Self.lock.withLock {
            let records = try keychain.records(service: service)
            let primary = try records[saved.account].map { try decode($0) }
            let legacy = try records["latest"].map { try decode($0) }
            guard let current = primary ?? legacy.flatMap({ $0.receiptID == saved.receiptID ? $0 : nil }),
                  current.receiptID == saved.receiptID, current.token == saved.token,
                  current.environment == saved.environment, current.ownerID == saved.ownerID,
                  current.intention == saved.intention else { throw AccountDeletionStorageFailure.identityConflict }
            if let legacy, legacy.receiptID == saved.receiptID {
                guard legacy.token == saved.token, legacy.environment == saved.environment,
                      legacy.ownerID == nil || legacy.ownerID == saved.ownerID else { throw AccountDeletionStorageFailure.identityConflict }
                // Remove the matching legacy first. If deletion fails or the
                // process stops here, its v2 copy remains usable, not resurrected.
                if let data = records["latest"] { try keychain.delete(service: service, account: "latest", matching: data) }
            }
            if let data = records[saved.account] {
                try keychain.delete(service: service, account: saved.account, matching: data)
            }
        }
    }
    private func matching(_ saved: Saved) throws -> Saved {
        try saved.validate(environment: environment)
        guard let current = try readAndMigrate().first(where: { $0.id == saved.id }),
              current.token == saved.token, current.ownerID == saved.ownerID, current.intention == saved.intention else {
            throw AccountDeletionStorageFailure.identityConflict
        }
        return current
    }
}

/// Only the destructive deletion POST can emit this typed RFC 7807 conflict.
/// The optional server receipt carries no tracking credential.
public struct AccountDeletionRequestConflict: Error, Sendable, CustomStringConvertible {
    public let receipt: AccountDeletionReceipt?
    public var description: String { "AccountDeletionRequestConflict(redacted)" }
}

public struct AccountDeletionDelivery: Sendable {
    public enum Outcome: Sendable { case accepted, uncertain, conflict, rejected }
    public let outcome: Outcome
    public let saved: AccountDeletionReceiptStorage.Saved?
    public let status: AccountDeletionReceipt?
    public let detail: String?
    public var acknowledged: Bool { outcome == .accepted }
}

/// Retain every credential before exactly one destructive POST. Errors after
/// that boundary never claim that nothing was sent, and never trigger a replay.
public func deliverAccountDeletion(api: APIClient, store: any AccountDeletionReceiptStore,
    ownerID: String, intention: UUID, proof: AccountDeletionProof, expectedContext: UUID) async throws -> AccountDeletionDelivery {
    try proof.validate(purpose: .request, intention: intention)
    guard let prepared = proof.acompanhamento else { throw APIError.invalidResponse }
    try prepared.validate()
    guard await api.requestContextID() == expectedContext, store.environment == api.environment else { throw APIError.contextChanged }
    try Task.checkCancellation()
    let reservation = try store.prepare(prepared, ownerID: ownerID, intention: intention)
    let saved = reservation.saved
    guard saved.environment == api.environment, saved.ownerID == ownerID else { throw APIError.contextChanged }
    let uncertain = "O resultado deste pedido ainda não foi confirmado. Os protocolos anteriores continuam guardados. Atualize o acompanhamento; o aplicativo não repetirá o pedido automaticamente."
    guard reservation.maySubmit else {
        return AccountDeletionDelivery(outcome: .uncertain, saved: saved, status: nil, detail: uncertain)
    }
    do {
        let result = try await api.requestAccountDeletion(intention: intention, proof: proof,
            expectedContext: expectedContext, trackingID: prepared.id)
        guard result.recibo.id == saved.receiptID, result.reciboToken == saved.token else { throw APIError.invalidResponse }
        let updated = try? store.recordOutcome(saved, outcome: .accepted)
        return AccountDeletionDelivery(outcome: .accepted, saved: updated ?? saved, status: result.recibo,
            detail: updated == nil ? "O pedido foi recebido. O protocolo está guardado, mas não foi possível atualizar sua anotação local. Consulte o acompanhamento." : nil)
    } catch let conflict as AccountDeletionRequestConflict {
        _ = try? store.recordOutcome(saved, outcome: .conflict)
        // A 409 without a valid active receipt can mean a different intention or
        // proof conflict. Do not turn it into the prepared B tracking token.
        guard let active = conflict.receipt, ![.completed, .cancelled].contains(active.estado),
              await api.requestContextID() == expectedContext else {
            return AccountDeletionDelivery(outcome: .conflict, saved: nil, status: conflict.receipt,
                detail: "O serviço não aceitou este novo pedido. Sua sessão foi mantida e os protocolos anteriores foram preservados. Consulte o estado da conta antes de tentar novamente.")
        }
        var selected: AccountDeletionReceiptStorage.Saved?
        if let local = try? store.all().first(where: { $0.receiptID == active.id && $0.environment == api.environment && $0.ownerID == ownerID }) {
            selected = local
        } else if let legacy = try? store.all().first(where: { $0.receiptID == active.id && $0.environment == api.environment && $0.ownerID == nil }) {
            // A legacy token is never attributed to the logged-in person solely
            // because it happens to be present on this shared device.
            if let own = try? await api.accountDeletionStatus(expectedContext: expectedContext),
               own.recibo?.id == active.id, await api.requestContextID() == expectedContext {
                selected = try? store.associateLegacy(legacy, ownerID: ownerID, confirmedReceiptID: active.id)
            }
        }
        return AccountDeletionDelivery(outcome: .conflict, saved: selected, status: active,
            detail: selected == nil ? "Já há um pedido ativo. Este aparelho não tem o protocolo privado correspondente a esta conta. Sua sessão foi mantida e nenhum protocolo foi substituído." : "Já há um pedido ativo para esta conta. O acompanhamento exibido é o protocolo original; o novo protocolo preparado não o substituiu.")
    } catch {
        if let failure = error as? APIError, let status = failure.statusCode,
           [400, 401, 403, 404, 405, 410, 412, 422, 429].contains(status) {
            _ = try? store.recordOutcome(saved, outcome: .rejected)
            let detail: String
            switch status {
            case 401: detail = "A confirmação de identidade não foi aceita. Entre novamente antes de solicitar a exclusão."
            case 403: detail = "O serviço não autorizou a exclusão desta conta. Confira sua sessão antes de continuar."
            case 429: detail = "O serviço recusou este pedido por excesso de tentativas. Aguarde antes de tentar novamente."
            default: detail = "O serviço recusou este pedido de exclusão. Confira a confirmação de identidade e prepare uma nova tentativa. Os protocolos anteriores foram preservados."
            }
            return AccountDeletionDelivery(outcome: .rejected, saved: nil, status: nil, detail: detail)
        }
        let updated = try? store.recordOutcome(saved, outcome: .uncertain)
        return AccountDeletionDelivery(outcome: .uncertain, saved: updated ?? saved, status: nil, detail: uncertain)
    }
}

private func accountDate(_ string: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
}
