import Foundation
import Testing
@testable import AtendeBemCore

@Test func communityAvatarNeverUsesAnonymousIdentityOrExternalAddress() {
    #expect(CommunityAvatarReference.mediaID("mid_avatar-123") == "mid_avatar-123")
    #expect(CommunityAvatarReference.mediaID("mid_avatar-123", anonymous: true) == nil)
    for value in ["", "../secret", "https://example.invalid/avatar", "file:///photo", "//example.invalid", "image?token=value", "image#fragment", "image%2Fsecret", "image\\secret", " image", "image\n", String(repeating: "a", count: 201)] {
        #expect(CommunityAvatarReference.mediaID(value) == nil)
    }
    #expect(CommunityAvatarReference.mediaID(nil) == nil)
}

@Test func communityProfileImagesDecodeWithoutRequiringThemForOlderResponses() throws {
    let base = #"{"id":"post-fiction","autorNome":"Profissional Fictício","conteudo":"Publicação fictícia","tipo":"post","anonimo":false,"curtidas":0,"compartilhamentos":0,"curtiu":false,"salvou":false,"criadoEm":"2030-01-01T00:00:00Z"}"#
    let decoder = JSONDecoder()
    let original = try decoder.decode(CommunityPost.self, from: Data(base.utf8))
    #expect(original.autorAvatarMidiaId == nil)
    let withAvatar = String(base.dropLast()) + #", "autorAvatarMidiaId":"mid_fixture"}"#
    #expect(try decoder.decode(CommunityPost.self, from: Data(withAvatar.utf8)).autorAvatarMidiaId == "mid_fixture")
    let suggestion = #"{"usuarioId":"member-fiction","nome":"Profissional Fictício","seguidores":0,"avatarMidiaId":"mid_fixture"}"#
    #expect(try decoder.decode(CommunitySuggestion.self, from: Data(suggestion.utf8)).avatarMidiaId == "mid_fixture")
    let member = #"{"usuarioId":"member-fiction","nome":"Profissional Fictício","avatarMidiaId":"mid_fixture"}"#
    #expect(try decoder.decode(CommunityConversation.Member.self, from: Data(member.utf8)).avatarMidiaId == "mid_fixture")
}

@Test func suspendedSocialImagesDoNotTransmitCredentials() async throws {
    for environment in RuntimeEnvironment.allCases {
        let transport = StubTransport { _ in Issue.record("Suspended media must not reach the network"); return ("", 500) }
        let api = APIClient(storage: MemoryStorage(), transport: transport, environment: environment)
        await #expect(throws: APIError.featureUnavailable) { _ = try await api.communityImage(id: "mid_fixture") }
        #expect(await transport.all().isEmpty)
    }
}
