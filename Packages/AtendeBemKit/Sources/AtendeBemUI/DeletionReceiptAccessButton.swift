import AtendeBemCore
import SwiftUI

/// Receipts select their own fixed origin even when login/installation recovery is unavailable.
struct DeletionReceiptAccessButton: View {
    @Environment(AppState.self) private var app
    @State private var saved: [AccountDeletionReceiptStorage.Saved] = []
    @State private var choosing = false
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading) {
            Button("Acompanhar exclusão da conta") {
                do {
                    saved = try RuntimeEnvironment.allCases.flatMap { try AccountDeletionReceiptStorage(environment: $0).all() }
                    app.deletionReceiptDetail = nil
                    if saved.count == 1 { app.deletionReceipt = saved[0] }
                    else if saved.isEmpty { error = "Não há protocolo de exclusão guardado neste aparelho." }
                    else { choosing = true }
                } catch { self.error = message(for: error) }
            }.frame(minHeight: 44)
            if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }
        .confirmationDialog("Qual protocolo deseja acompanhar?", isPresented: $choosing) {
            ForEach(saved) { receipt in
                Button("\(receipt.environment == .sandbox ? "Teste" : "Produção") · \(receipt.receiptID.uuidString)") { app.deletionReceipt = receipt }
            }
        }
    }
}
