#if os(macOS)
import AppKit
import SwiftUI
import Testing
import AtendeBemCore
@testable import AtendeBemUI

@MainActor @Test func agendaDateFitsSmallAndStandardWidths() throws {
    let monday = try #require(ClinicClock.parseInstant("2026-12-21T12:00:00Z"))
    for width in [CGFloat(320), CGFloat(390)] {
        for size in [DynamicTypeSize.large, .accessibility3] {
            let row = AgendaDateLabel(date: monday)
                .environment(\.dynamicTypeSize, size)
                .environment(\.locale, Locale(identifier:"pt_BR"))
                .padding(.horizontal,16)
                .frame(width: width - 40)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal,20)
                .padding(.vertical,8)
                .background(Brand.background)
            let renderer = ImageRenderer(content: row)
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == Int(width))
            #expect(image.height >= 60)
            if let directory = ProcessInfo.processInfo.environment["AGENDA_DATE_FIXTURES"] {
                let target = URL(fileURLWithPath:directory)
                    .appendingPathComponent("agenda-\(Int(width))-\(size.isAccessibilitySize ? "large" : "normal").png")
                let data = try #require(NSBitmapImageRep(cgImage:image).representation(using:.png, properties:[:]))
                try data.write(to: target)
            }
        }
    }
}
#endif
