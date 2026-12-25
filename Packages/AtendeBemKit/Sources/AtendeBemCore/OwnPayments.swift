import Foundation

public extension User {
    /// Matches GET /financeiro/repasses/meus; does not grant clinic-wide financial access.
    var canReadOwnPayments: Bool {
        containsAnyRole(["medico", "dentista", "fisioterapeuta", "psicologo", "fonoaudiologo", "nutricionista", "gestor", "admin"])
    }
}

public enum OwnPaymentsCoverage: Equatable, Sendable {
    case notMeasured, predatesTracking, partial, recorded
}

/// Personal projection: deliberately excludes the clinic's revenue from the professional's payments.
public struct OwnPaymentsSnapshot: Decodable, Sendable {
    public struct Period: Decodable, Sendable {
        public let de: String?
        public let ate: String?
    }
    public struct Transfer: Decodable, Sendable, Identifiable {
        public let id: String
        public let data: String
        public let valor: Decimal
        public let status: String
        public let descricao: String?
        public let liquidadoEm: String?
        public var statusTitle: String {
            switch status {
            case "pago", "recebido": "Pago"
            case "pendente": "Pendente"
            case "cancelado": "Cancelado"
            default: "Situação não reconhecida"
            }
        }
    }
    public struct Transfers: Decodable, Sendable {
        public let pago: Decimal
        public let pendente: Decimal
        public let itens: [Transfer]
    }
    public struct Renewals: Decodable, Sendable {
        public let quantidade: Int
        public let valor: Decimal
    }
    public let periodo: Period
    public let medidoDesde: String?
    public let repasses: Transfers
    public let renovacoes: Renewals

    private enum CodingKeys: String, CodingKey { case periodo, medidoDesde, repasses, renovacoes }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        periodo = try values.decode(Period.self, forKey: .periodo)
        // Missing metadata is a broken contract, not a measured balance of zero.
        medidoDesde = try values.decode(String?.self, forKey: .medidoDesde)
        repasses = try values.decode(Transfers.self, forKey: .repasses)
        renovacoes = try values.decode(Renewals.self, forKey: .renovacoes)
    }

    public var coverage: OwnPaymentsCoverage {
        guard let since = medidoDesde else { return .notMeasured }
        if let end = periodo.ate, end < since { return .predatesTracking }
        if let start = periodo.de, start >= since { return .recorded }
        return .partial
    }

    func validate(period: ReportingPeriod) throws {
        let start = ClinicClock.day(period.start), end = ClinicClock.day(period.end)
        guard periodo.de == start, periodo.ate == end,
              medidoDesde.map(Self.isCivilDate) ?? true,
              [repasses.pago, repasses.pendente, renovacoes.valor].allSatisfy(Self.isFinite),
              renovacoes.quantidade >= 0,
              Set(repasses.itens.map(\.id)).count == repasses.itens.count else { throw APIError.invalidResponse }
        for item in repasses.itens {
            guard !item.id.isEmpty, Self.isCivilDate(item.data), item.data >= start, item.data <= end,
                  item.liquidadoEm.map(Self.isCivilDate) ?? true,
                  Self.isFinite(item.valor) else { throw APIError.invalidResponse }
        }
    }

    private static func isFinite(_ value: Decimal) -> Bool {
        !value.isNaN && NSDecimalNumber(decimal: value).doubleValue.isFinite
    }
    private static func isCivilDate(_ value: String) -> Bool {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = ClinicClock.timeZone
        formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }
}

public struct OwnPaymentsService: Sendable {
    public let api: APIClient
    public init(api: APIClient) { self.api = api }
    public func read(period: ReportingPeriod, user: User) async throws -> OwnPaymentsSnapshot {
        guard user.canReadOwnPayments else { throw APIError.http(403) }
        let context = await api.requestContextID()
        try Task.checkCancellation()
        let result: OwnPaymentsSnapshot = try await api.get(["financeiro", "repasses", "meus"], query: period.queryItems)
        try Task.checkCancellation()
        guard await api.requestContextID() == context else { throw APIError.contextChanged }
        try result.validate(period: period)
        return result
    }
}
