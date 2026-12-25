import Foundation
import Testing
@testable import AtendeBemCore

@MainActor private final class CPFContextValidity {
    var isCurrent = true
}

private func cpfUser(_ roles: [String]) throws -> User {
    let data = try JSONSerialization.data(withJSONObject: ["id": "professional-test", "nome": "Profissional Teste", "email": "test@example.invalid", "papeis": roles])
    return try JSONDecoder().decode(User.self, from: data)
}

private func cpfAPI(_ transport: StubTransport) async throws -> APIClient {
    let tokens = try JSONDecoder().decode(TokenPair.self, from: Data(#"{"accessToken":"test-access","refreshToken":"test-refresh","expiraEm":900}"#.utf8))
    let api = APIClient(storage: MemoryStorage(StoredSession(tokens: tokens)), transport: transport)
    _ = try await api.restoreSession()
    return api
}

@Test func patientCPFRequiresCareRoleBeforeAnyRequest() async throws {
    let transport = StubTransport { _ in (#"{"id":"patient-test","cpf":null}"#, 200) }
    let api = try await cpfAPI(transport)
    let context = await api.requestContextID()
    let service = PatientCPFService(api: api)
    for roles in [["recepcao"], ["gestor"], ["admin"], []] {
        let user = try cpfUser(roles)
        #expect(!user.canRevealPatientCPF)
        await #expect(throws: APIError.http(403)) {
            try await service.reveal(patientID: "patient-test", user: user, context: context)
        }
    }
    #expect(await transport.all().isEmpty)
    for role in User.careRoles {
        let user = try cpfUser([role])
        #expect(user.canRevealPatientCPF)
        let result = try await service.reveal(patientID: "patient-test", user: user, context: context)
        #expect(result.cpf == nil)
    }
    #expect(try cpfUser(["admin", "medico"]).canRevealPatientCPF)
}

@Test func patientCPFUsesOnlyTheScopedCareRoute() async throws {
    let transport = StubTransport { request in
        #expect(request.url?.path == "/v1/pacientes/patient-test/cpf")
        #expect(request.url?.query == nil)
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
        return (#"{"id":"patient-test","cpf":"00000000000"}"#, 200)
    }
    let api = try await cpfAPI(transport)
    let result = try await PatientCPFService(api: api).reveal(patientID: "patient-test", user: cpfUser(["medico"]), context: api.requestContextID())
    #expect(result.cpf == "00000000000")
}

@Test(arguments: [
    #"{"id":"other-patient","cpf":"00000000000"}"#,
    #"{"id":"patient-test","cpf":"000.000.000-00"}"#,
    #"{"id":"patient-test","cpf":"0000000000"}"#,
    #"{"id":"patient-test","cpf":"0000000000a"}"#,
    #"{"id":"patient-test","cpf":""}"#,
    #"{"id":"patient-test"}"#
]) func patientCPFRejectsWrongIdentityAndMalformedOrMissingValue(_ body: String) async throws {
    let api = try await cpfAPI(StubTransport { _ in (body, 200) })
    let context = await api.requestContextID()
    await #expect(throws: APIError.invalidResponse) {
        try await PatientCPFService(api: api).reveal(patientID: "patient-test", user: cpfUser(["medico"]), context: context)
    }
}

@Test func patientCPFAuditReadIsNotReplayedAfterUnauthorizedResponse() async throws {
    let transport = StubTransport { _ in ("{}", 401) }
    let api = try await cpfAPI(transport)
    let context = await api.requestContextID()
    await #expect(throws: APIError.http(401)) {
        try await PatientCPFService(api: api).reveal(patientID: "patient-test", user: cpfUser(["medico"]), context: context)
    }
    #expect(await transport.count("/v1/pacientes/patient-test/cpf") == 1)
    #expect(await transport.count("/v1/auth/refresh") == 0)
}

@Test func patientCPFResponseFromPreviousClinicIsRejected() async throws {
    let gate = ResponseGate()
    let transport = StubTransport { request in
        if request.url?.path == "/v1/auth/trocar-clinica" {
            return (#"{"accessToken":"next-access","refreshToken":"next-refresh","expiraEm":900}"#, 200)
        }
        await gate.suspend()
        return (#"{"id":"patient-test","cpf":"00000000000"}"#, 200)
    }
    let api = try await cpfAPI(transport)
    let context = await api.requestContextID()
    let pending = Task { try await PatientCPFService(api: api).reveal(patientID: "patient-test", user: cpfUser(["medico"]), context: context) }
    try await gate.waitForRequest()
    try await api.switchClinic(id: "other-clinic")
    await gate.resume()
    await #expect(throws: APIError.contextChanged) { try await pending.value }
}

@Test @MainActor func patientCPFIsNotLoadedUntilExplicitActionAndCanBeHidden() async throws {
    let transport = StubTransport { _ in (#"{"id":"patient-test","cpf":"00000000000"}"#, 200) }
    let api = try await cpfAPI(transport)
    let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID())
    #expect(state.cpf == nil && !state.isLoading && !state.isUnavailable)
    #expect(await transport.all().isEmpty)
    await state.reveal(user: try cpfUser(["medico"]))
    #expect(state.cpf == "00000000000")
    #expect(state.formattedCPF == "000.000.000-00")
    state.hide()
    #expect(state.cpf == nil && state.formattedCPF == nil && state.failure == nil && !state.isUnavailable)
}

@Test @MainActor func patientCPFNullMeansUnavailableWhileFailuresRemainErrors() async throws {
    let api = try await cpfAPI(StubTransport { _ in (#"{"id":"patient-test","cpf":null}"#, 200) })
    let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID())
    await state.reveal(user: try cpfUser(["medico"]))
    #expect(state.cpf == nil && state.isUnavailable && state.failure == nil)
    let failedAPI = try await cpfAPI(StubTransport { _ in ("{}", 503) })
    let failed = PatientCPFDisclosure(api: failedAPI, patientID: "patient-test", context: await failedAPI.requestContextID())
    await failed.reveal(user: try cpfUser(["medico"]))
    #expect(failed.failure as? APIError == .http(503))
    #expect(failed.cpf == nil && !failed.isUnavailable && !failed.isLoading)
}

@Test @MainActor func patientCPFHideDiscardsLateResponseAndRepeatedTapDoesNotDuplicateRead() async throws {
    let gate = ResponseGate()
    let transport = StubTransport { _ in
        await gate.suspend()
        return (#"{"id":"patient-test","cpf":"00000000000"}"#, 200)
    }
    let api = try await cpfAPI(transport)
    let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID())
    let user = try cpfUser(["medico"])
    let pending = Task { await state.reveal(user: user) }
    try await gate.waitForRequest()
    await state.reveal(user: user)
    #expect(await transport.all().count == 1)
    state.hide()
    await gate.resume()
    await pending.value
    #expect(state.cpf == nil && !state.isLoading && state.failure == nil && !state.isUnavailable)
}

@Test @MainActor func patientCPFChangedPermissionOrContextClearsExistingValue() async throws {
    let transport = StubTransport { _ in (#"{"id":"patient-test","cpf":"00000000000"}"#, 200) }
    let api = try await cpfAPI(transport)
    let validity = CPFContextValidity()
    let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID(), isContextCurrent: { validity.isCurrent })
    await state.reveal(user: try cpfUser(["medico"]))
    #expect(state.cpf != nil)
    validity.isCurrent = false
    await state.reveal(user: try cpfUser(["medico"]))
    #expect(state.cpf == nil && !state.isLoading)
    #expect(await transport.all().count == 1)
    validity.isCurrent = true
    await state.reveal(user: try cpfUser(["recepcao"]))
    #expect(state.cpf == nil && state.failure as? APIError == .http(403))
    #expect(await transport.all().count == 1)
}

@Test @MainActor func patientCPFContextRevocationAndCancellationRejectLateValues() async throws {
    for cancel in [false, true] {
        let gate = ResponseGate()
        let api = try await cpfAPI(StubTransport { _ in
            await gate.suspend()
            return (#"{"id":"patient-test","cpf":"00000000000"}"#, 200)
        })
        let validity = CPFContextValidity()
        let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID(), isContextCurrent: { validity.isCurrent })
        let pending = Task { await state.reveal(user: try cpfUser(["medico"])) }
        try await gate.waitForRequest()
        if cancel { pending.cancel() } else { validity.isCurrent = false }
        await gate.resume()
        try await pending.value
        #expect(state.cpf == nil && !state.isLoading && !state.isUnavailable)
    }
}

@Test @MainActor func patientCPFInactiveRowCannotLoadFromQueuedButtonTask() async throws {
    let transport = StubTransport { _ in (#"{"id":"patient-test","cpf":"00000000000"}"#, 200) }
    let api = try await cpfAPI(transport)
    let state = PatientCPFDisclosure(api: api, patientID: "patient-test", context: await api.requestContextID())
    state.invalidate()
    await state.reveal(user: try cpfUser(["medico"]))
    #expect(state.cpf == nil && !state.isLoading)
    #expect(await transport.all().isEmpty)
}
