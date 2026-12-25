import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum Brand {
    public static let primary = Color(red: 12/255, green: 122/255, blue: 99/255)
    public static let secondary = Color(red: 20/255, green: 71/255, blue: 110/255)
    static let navy = Color(red: 10/255, green: 44/255, blue: 71/255)
    static let mist = Color(red: 169/255, green: 201/255, blue: 218/255)
    static let ink = adaptive(0x0A2A42, 0xEAF4F8)
    static let muted = adaptive(0x4F6D86, 0x94B3C5)
    static let line = adaptive(0xDBE7EF, 0x1A3A4F)
    static let surface = adaptive(0xFFFFFF, 0x0B2233)
    static let soft = adaptive(0xE2EDF4, 0x12344D)
    public static let background = adaptive(0xF5F8FA, 0x05131E)
    public static let accent = adaptive(0x14476E, 0x82C7F2)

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
