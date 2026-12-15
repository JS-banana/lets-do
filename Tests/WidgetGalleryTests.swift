import SwiftUI
import WidgetKit
import XCTest
@testable import LetsDo

final class WidgetGalleryTests: XCTestCase {
    func testSamplesCoverTodayAndThisWeekAcrossYearBoundary() throws {
        let monday = try Day("2026-12-28")
        for offset in 0..<7 {
            let day = monday.adding(days: offset)
            let samples = CalendarTask.gallerySamples(on: day)
            XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
            let today = TodayTasks(samples, on: day, timeZone: .current)
            XCTAssertEqual(today.scheduled.count, 2)
            XCTAssertTrue(today.earlier.isEmpty)
            let week = try XCTUnwrap(WeekTaskOverview.make(today: day, tasks: samples, timeZone: .current))
            XCTAssertEqual(week.weekStart, monday)
            XCTAssertEqual(week.pendingCount, 1)
            XCTAssertFalse(week.rows.isEmpty)
        }
    }

    @MainActor
    func testGalleryLayouts() throws {
        let day = try Day("2026-12-15")
        let samples = CalendarTask.gallerySamples(on: day)
        let layouts: [(CalendarWidgetMode, WidgetFamily)] = [
            (.today, .systemSmall), (.today, .systemMedium),
            (.week, .systemMedium), (.week, .systemLarge), (.week, .systemExtraLarge),
            (.month, .systemLarge), (.month, .systemExtraLarge)
        ]
        for (mode, family) in layouts {
            let width: CGFloat = family == .systemSmall ? 164 : family == .systemExtraLarge ? 704 : 344
            let height: CGFloat = family == .systemSmall || family == .systemMedium ? 164 : 344
            let widget = WidgetCalendarView(date: day.date(in: .current), tasks: samples,
                                            mode: mode, family: family, isPreview: true)
                .frame(width: width, height: height)
                .background(AppStyle.surface(.light))
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: widget)
            renderer.scale = 2
            let pixels = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            // A successfully allocated, correctly sized but blank card is still a failure.
            let hasContent = stride(from: 0, to: pixels.pixelsHigh, by: 6).contains { y in
                stride(from: 0, to: pixels.pixelsWide, by: 6).contains { x in
                    guard let color = pixels.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                    return color.alphaComponent > 0.5 && color.brightnessComponent < 0.7
                }
            }
            XCTAssertTrue(hasContent, "Blank \(mode) preview for \(family)")
            let image = NSImage(size: NSSize(width: width, height: height))
            image.addRepresentation(pixels)
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = "gallery-\(mode)-\(family.rawValue)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
