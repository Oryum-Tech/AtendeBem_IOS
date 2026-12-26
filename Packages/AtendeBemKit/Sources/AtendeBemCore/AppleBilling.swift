import Foundation

/// Contract v1 from the isolated billing service. These values describe server
/// reconciliation; StoreKit verification alone never authorizes clinical access.
public enum AppleBillingEnvironment: String, Decodable, Sendable { case production = "Production", sandbox = "Sandbox" }
public enum AppleBillingPeriod: String, Decodable, Sendable { case month = "P1M", year = "P1Y" }
public enum BillingProvider: String, Codable, Sendable { case trial, stripe, appStore = "app_store" }
public enum AppleSubscriptionState: String, Decodable, Sendable { case ativa, expirada, retry, grace, revogada }
public enum BillingAccessState: String, Decodable, Sendable { case trial, ativa, inadimplente, cancelada }
public enum BillingPropagation: String, Decodable, Sendable { case confirmada, pendente }

public struct AppleBillingProduct: Decodable, Sendable, Identifiable {
    public let produtoId: String
    public let planoId: String
    public let grupoId: String
    public let periodo: AppleBillingPeriod
    public let nome: String
    public let recursos: [String]
    public let profissionais: Int?
    public var id: String { produtoId }
}

public struct AppleBillingCatalog: Decodable, Sendable {
    public let ambiente: AppleBillingEnvironment
    public let produtos: [AppleBillingProduct]

    public func validate() throws {
        guard (1...50).contains(produtos.count), Set(produtos.map(\.produtoId)).count == produtos.count,
              produtos.allSatisfy({ product in
                  [product.produtoId, product.planoId, product.grupoId, product.nome].allSatisfy(billingNonempty)
                      && (product.profissionais == nil || product.profissionais! > 0)
              }) else { throw APIError.invalidResponse }
    }
}

public struct ApplePurchaseContext: Codable, Sendable {
    public let contextoId: UUID
    public let clinicaId: String
    public let appAccountToken: UUID
    public let produtoId: String
    public let expiraEm: String
    public let provedorAtual: BillingProvider

    public func validate(clinicID: String, productID: String, now: Date = .now) throws {
        guard clinicaId == clinicID, produtoId == productID,
              let expiry = billingDate(expiraEm), expiry > now else { throw APIError.invalidResponse }
    }
}

public struct AppleBillingAccess: Decodable, Sendable {
    public let clinicaId: String
    public let planoId: String
    public let provedor: BillingProvider
    public let estadoApple: AppleSubscriptionState?
    public let estadoEfetivo: BillingAccessState
    public let acessoAte: String?
    public let versao: Int
    public let propagacao: BillingPropagation
    public let recursos: [String]
    public let podeComprar: Bool
    public let appAccountToken: UUID?

    public func validate(clinicID: String) throws {
        guard clinicaId == clinicID, billingNonempty(planoId), versao >= 0,
              acessoAte == nil || billingDate(acessoAte!) != nil,
              provedor != .appStore || estadoApple != nil else { throw APIError.invalidResponse }
    }
}

public struct AppleTransactionReceipt: Decodable, Sendable {
    public enum State: String, Decodable, Sendable { case confirmada, aguardandoConfirmacao = "aguardando_confirmacao" }
    public let recebida: Bool
    public let duplicada: Bool
    public let estado: State
    public let acesso: AppleBillingAccess

    /// Finish only after durable server delivery and confirmed identity projection.
    /// Refresh the session afterward; this does not replace server authorization.
    public var deliveryConfirmed: Bool { recebida && estado == .confirmada && acesso.propagacao == .confirmada }
    public func validate(clinicID: String) throws {
        guard recebida else { throw APIError.invalidResponse }
        try acesso.validate(clinicID: clinicID)
    }
}

struct ApplePurchaseContextRequest: Encodable, Sendable {
    let produtoId: String
    let chaveIdempotencia: UUID
}

struct AppleTransactionRequest: Encodable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let contextoId: UUID?
    let transacaoAssinada: String
    var description: String { "AppleTransactionRequest(redacted)" }
    var debugDescription: String { description }

    init(contextID: UUID?, signedTransaction: String) throws {
        let segments = signedTransaction.split(separator: ".", omittingEmptySubsequences: false)
        guard signedTransaction.utf8.count <= 64_000, segments.count == 3,
              segments.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) })
        else { throw APIError.invalidResponse }
        contextoId = contextID
        transacaoAssinada = signedTransaction
    }
}

private func billingNonempty(_ value: String) -> Bool {
    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 500
}

private func billingDate(_ value: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
}
