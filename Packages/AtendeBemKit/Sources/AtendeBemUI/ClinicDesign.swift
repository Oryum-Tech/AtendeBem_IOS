import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ClinicMark: View {
    let width: CGFloat
    private static let logoBytes: Data? = Bundle.module.url(forResource: "ClinicMark", withExtension: "jpg")
        .flatMap { try? Data(contentsOf: $0) }
    var body: some View {
        Group {
            if let bytes = Self.logoBytes {
                #if canImport(UIKit)
                if let logo = UIImage(data: bytes) { Image(uiImage: logo).resizable().scaledToFit() }
                #else
                if let logo = NSImage(data: bytes) { Image(nsImage: logo).resizable().scaledToFit() }
                #endif
            } else { BrandLogoView() }
        }.padding(width * 0.08).frame(width: width).background(.white, in: RoundedRectangle(cornerRadius: width * 0.22))
            .accessibilityLabel("AtendeBem")
    }
}

struct ClinicWelcome: View {
    let enter: () -> Void
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ClinicMark(width: 108).shadow(color: .black.opacity(0.22), radius: 14, y: 8)
                    Spacer(minLength: 34)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 17))
                        for p in [CGPoint(x:96,y:17), CGPoint(x:106,y:4), CGPoint(x:120,y:30),
                                  CGPoint(x:130,y:17), CGPoint(x:320,y:17)] { path.addLine(to: p) }
                    }.trim(from: 0, to: drawn || reduced ? 1 : 0)
                        .stroke(Color(red:69/255, green:200/255, blue:168/255), lineWidth: 2.5)
                        .frame(maxWidth: 320, minHeight: 34, maxHeight: 34).clipped()
                        .onAppear { withAnimation(.easeOut(duration: 1.6)) { drawn = true } }
                        .accessibilityHidden(true)
                    Text("AtendeBem").font(.system(size: 38, weight: .heavy)).tracking(-1.3).padding(.top, 22)
                    Text("O dia da clínica, numa fila só.").font(.title3.weight(.medium)).foregroundStyle(Brand.mist)
                        .padding(.top, 14).padding(.bottom, 40)
                    Button(action: enter) { choice("Sou da clínica", "Agenda, consulta e receitas", primary: true) }
                        .accessibilityIdentifier("login.clinic")
                    Link(destination: URL(string: "https://apps.apple.com/br/app/meu-prontu%C3%A1rio-rem%C3%A9dios/id6777473301")!) {
                        choice("Sou paciente", "Meu Prontuário", primary: false)
                    }.accessibilityHint("Abre o Meu Prontuário na App Store").padding(.top, 12)
                    HStack(spacing: 24) {
                        NavigationLink("Planos") { WelcomeView() }
                        NavigationLink("Privacidade e suporte") { PrivacySupportView() }
                    }.font(.footnote.bold()).foregroundStyle(Brand.mist)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.top, 18)
                }.buttonStyle(.plain).foregroundStyle(.white)
                    .frame(maxWidth: 520, minHeight: min(640, geo.size.height * 0.86), alignment: .leading)
                    .padding(24).frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }.background(RadialGradient(colors: [Color(red:17/255,green:64/255,blue:95/255),Brand.navy],
                                    center: .top, startRadius: 0, endRadius: 530).ignoresSafeArea())
    }

    private func choice(_ title: String, _ hint: String, primary: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold())
                Text(hint).font(.subheadline.weight(.medium)).opacity(0.78)
            }
            Spacer()
            Image(systemName: "chevron.right").opacity(0.6)
        }.padding(.horizontal, 22).padding(.vertical, 16).frame(minHeight: 84)
            .foregroundStyle(primary ? Brand.navy : Color.white)
            .background(primary ? .white : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.18)))
    }
}

extension View {
    func clinicList() -> some View {
        self.scrollContentBackground(.hidden).background(Brand.background)
            .environment(\.defaultMinListRowHeight, 56)
    }
}
