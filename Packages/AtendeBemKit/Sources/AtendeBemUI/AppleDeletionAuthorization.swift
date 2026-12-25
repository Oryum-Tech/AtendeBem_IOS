import AuthenticationServices
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Short-lived, account-deletion authorization. Credentials never enter app state or storage.
@MainActor
final class AppleDeletionAuthorization: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    struct Credential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
        let identityToken: String
        let authorizationCode: String
        var description: String { "AppleDeletionCredential(redacted)" }
        var debugDescription: String { description }
    }
    enum Failure: LocalizedError {
        case cancelled, unavailable, invalidCredential
        var errorDescription: String? {
            switch self {
            case .cancelled: "Confirmação Apple cancelada. Nenhum pedido de exclusão foi enviado."
            case .unavailable: "Não foi possível abrir a confirmação Apple. Tente novamente com o app em primeiro plano."
            case .invalidCredential: "A Apple não forneceu a confirmação necessária. Tente novamente."
            }
        }
    }
    private var continuation: CheckedContinuation<Credential, Error>?
    private var controller: ASAuthorizationController?
    private var anchor: ASPresentationAnchor?

    func authorize(nonce: String) async throws -> Credential {
        guard continuation == nil, let window = presentationWindow() else { throw Failure.unavailable }
        anchor = window
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = nonce
        request.requestedScopes = []
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                let controller = ASAuthorizationController(authorizationRequests: [request])
                controller.delegate = self
                controller.presentationContextProvider = self
                self.controller = controller
                controller.performRequests()
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError())) }
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard controller === self.controller,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8),
              let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8),
              !token.isEmpty, !code.isEmpty else {
            if controller === self.controller { finish(.failure(Failure.invalidCredential)) }
            return
        }
        finish(.success(Credential(identityToken: token, authorizationCode: code)))
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        guard controller === self.controller else { return }
        let cancelled = (error as NSError).domain == ASAuthorizationError.errorDomain
            && (error as NSError).code == ASAuthorizationError.canceled.rawValue
        finish(.failure(cancelled ? Failure.cancelled : Failure.unavailable))
    }
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        // The window is captured before issuing the request and retained until its callback.
        anchor ?? ASPresentationAnchor()
    }
    func cancel() { finish(.failure(CancellationError())) }

    private func finish(_ result: Result<Credential, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        controller = nil
        anchor = nil
        continuation.resume(with: result)
    }
    private func presentationWindow() -> ASPresentationAnchor? {
#if canImport(UIKit)
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows).first(where: \.isKeyWindow)
#elseif canImport(AppKit)
        NSApplication.shared.keyWindow
#else
        nil
#endif
    }
}
