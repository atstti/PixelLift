import XCTest
@testable import PixelLiftCore

final class FramingTests: XCTestCase {
    func testManualSelectionAndLockedAspect() throws {
        var settings = FramingSettings()
        settings.aspectRatio = .square
        let selection = CropSelection(x1: 1, y1: 0.875, x2: 0.25, y2: 0.125)
        let plan = try settings.plan(in: PixelSize(width: 12, height: 8), selection: selection, scale: .two)
        XCTAssertEqual(plan.crop, PixelCrop(x: 4, y: 1, width: 6, height: 6))
        XCTAssertEqual(plan.output, PixelSize(width: 12, height: 12))
        XCTAssertEqual(plan.filenameSuffix, "2x")
    }

    func testPresetAndCustomDimensionsOverrideAspect() throws {
        var settings = FramingSettings()
        settings.aspectRatio = .square
        settings.preset = .vertical
        let source = PixelSize(width: 1920, height: 1080)
        let preset = try settings.plan(in: source, selection: .full, scale: .four)
        XCTAssertEqual(preset.crop.size, PixelSize(width: 608, height: 1080))
        XCTAssertEqual(preset.output, PixelSize(width: 1080, height: 1920))
        XCTAssertEqual(try preset.cloudScale(), .two)

        settings.preset = .custom
        settings.customWidth = "48"
        settings.customHeight = "60"
        let custom = try settings.plan(in: PixelSize(width: 12, height: 8), selection: .full, scale: .two)
        XCTAssertEqual(custom.output, PixelSize(width: 48, height: 60))
        XCTAssertEqual(custom.filenameSuffix, "48x60")
        XCTAssertEqual(try custom.cloudScale(), .eight)
    }

    func testZeroExcessiveAndDefaultSizes() throws {
        let source = PixelSize(width: 12, height: 8)
        let original = try FramingSettings().plan(in: source, selection: .full, scale: .four)
        XCTAssertTrue(original.crop.isFull(source))
        XCTAssertEqual(original.output, PixelSize(width: 48, height: 32))
        var settings = FramingSettings()
        settings.preset = .custom
        settings.customWidth = "0"
        XCTAssertThrowsError(try settings.plan(in: source, selection: .full, scale: .two)) {
            XCTAssertEqual($0 as? PixelLiftError, .invalidOutputSize)
        }
        settings.customWidth = "9999999"
        XCTAssertThrowsError(try settings.plan(in: source, selection: .full, scale: .two)) {
            XCTAssertEqual($0 as? PixelLiftError, .dimensionsTooLarge)
        }
    }
}
