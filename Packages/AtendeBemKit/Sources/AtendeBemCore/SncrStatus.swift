import Foundation

/// Read-only status for the current professional. `ativo` describes API configuration only;
/// it does not prove authentication, available numbers or prescription validity.
public struct SncrStatus: Decodable, Equatable, Sendable {
    public let ativo: Bool
    public let authUrl: String?
    /// The server derives this balance from stock. Keep both representations without adding them.
    public let saldo: [String: Int]
    /// Missing details in older responses remain unavailable rather than becoming zero stock.
    public let estoque: [StockCount]?
    public let estoqueBaixo: [StockCount]?
    public let limiteEstoqueBaixo: Int?

    private enum CodingKeys: String, CodingKey {
        case ativo, authUrl, saldo, estoque, estoqueBaixo, limiteEstoqueBaixo
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ativo = try values.decode(Bool.self, forKey: .ativo)
        authUrl = try values.decode(String?.self, forKey: .authUrl)
        saldo = try values.decode([String: Int].self, forKey: .saldo)
        guard saldo.values.allSatisfy({ $0 >= 0 }) else {
            throw DecodingError.dataCorruptedError(forKey: .saldo, in: values,
                debugDescription: "SNCR balances must be nonnegative counts.")
        }
        estoque = try values.decodeIfPresent([StockCount].self, forKey: .estoque)
        estoqueBaixo = try values.decodeIfPresent([StockCount].self, forKey: .estoqueBaixo)
        limiteEstoqueBaixo = try values.decodeIfPresent(Int.self, forKey: .limiteEstoqueBaixo)
        if let limiteEstoqueBaixo, limiteEstoqueBaixo < 0 {
            throw DecodingError.dataCorruptedError(forKey: .limiteEstoqueBaixo, in: values,
                debugDescription: "SNCR low-stock threshold must be nonnegative.")
        }
    }

    public struct StockCount: Decodable, Equatable, Sendable {
        /// Open string so a future server type is not discarded or mapped to another type.
        public let tipo: String
        public let livres: Int
        public let usados: Int

        private enum CodingKeys: String, CodingKey { case tipo, livres, usados }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            tipo = try values.decode(String.self, forKey: .tipo)
            livres = try values.decode(Int.self, forKey: .livres)
            usados = try values.decode(Int.self, forKey: .usados)
            guard livres >= 0, usados >= 0 else {
                throw DecodingError.dataCorruptedError(forKey: livres < 0 ? .livres : .usados,
                    in: values, debugDescription: "SNCR stock values must be nonnegative counts.")
            }
        }
    }
}
