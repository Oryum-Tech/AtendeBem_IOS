import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum Brand {
    public static let primary = Color(red: 6/255, green: 118/255, blue: 71/255) // #067647 verde real
    public static let secondary = Color(red: 20/255, green: 71/255, blue: 110/255)
    static let navy = Color(red: 10/255, green: 44/255, blue: 71/255)
    static let mist = Color(red: 169/255, green: 201/255, blue: 218/255)
    static let ink = adaptive(0x101828, 0xEAF4F8)
    static let muted = adaptive(0x475467, 0x94B3C5)
    static let line = adaptive(0xEAECF0, 0x1A3A4F)
    static let surface = adaptive(0xFFFFFF, 0x0B2233)
    static let soft = adaptive(0xE4F6EC, 0x12344D)
    public static let background = adaptive(0xFBFCFD, 0x05131E)
    public static let accent = adaptive(0x067647, 0x4ADE80)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            let n = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(n >> 16)/255, green: CGFloat((n >> 8) & 255)/255,
                           blue: CGFloat(n & 255)/255, alpha: 1)
        })
        #else
        Color(red: Double(light >> 16)/255, green: Double((light >> 8) & 255)/255, blue: Double(light & 255)/255)
        #endif
    }
}

public struct BrandLogoView: View {
    public init() {}

    public var body: some View {
        Image("ATDBLogo", bundle: .module)
            .resizable()
            .scaledToFit()
            .accessibilityLabel("AtendeBem")
    }
}
