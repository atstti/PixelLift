import Foundation

public struct PixelSize: Sendable, Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    func scaled(_ scale: UpscaleScale) throws -> PixelSize {
        try ImageLimits.check(width: width, height: height, scale: scale.rawValue)
        return PixelSize(width: width * scale.rawValue, height: height * scale.rawValue)
    }
}

public struct CropSelection: Sendable, Equatable {
    private let left: Double
    private let top: Double
    private let right: Double
    private let bottom: Double

    public static let full = CropSelection(x1: 0, y1: 0, x2: 1, y2: 1)

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        func clamp(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
        left = min(clamp(x1), clamp(x2))
        top = min(clamp(y1), clamp(y2))
        right = max(clamp(x1), clamp(x2))
        bottom = max(clamp(y1), clamp(y2))
    }

    public func pixels(in size: PixelSize) -> PixelCrop {
        let x = min(size.width - 1, Int((left * Double(size.width)).rounded()))
        let y = min(size.height - 1, Int((top * Double(size.height)).rounded()))
        let x2 = min(size.width, max(x + 1, Int((right * Double(size.width)).rounded())))
        let y2 = min(size.height, max(y + 1, Int((bottom * Double(size.height)).rounded())))
        return PixelCrop(x: x, y: y, width: x2 - x, height: y2 - y)
    }
}

public struct PixelCrop: Sendable, Equatable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int
    public var size: PixelSize { PixelSize(width: width, height: height) }

    public func isFull(_ size: PixelSize) -> Bool { x == 0 && y == 0 && self.size == size }

    func fit(_ aspect: PixelSize, wholeRatio: Bool) -> PixelCrop {
        var a = aspect.width
        var b = aspect.height
        while b != 0 { (a, b) = (b, a % b) }
        let unitWidth = aspect.width / a
        let unitHeight = aspect.height / a
        let units = wholeRatio ? min(width / unitWidth, height / unitHeight) : 0
        let ratio = Double(aspect.width) / Double(aspect.height)
        let w = units > 0 ? units * unitWidth : min(width, max(1, Int(min(Double(width), Double(height) * ratio).rounded())))
        let h = units > 0 ? units * unitHeight : min(height, max(1, Int(min(Double(height), Double(width) / ratio).rounded())))
        return PixelCrop(x: x + (width - w) / 2, y: y + (height - h) / 2, width: w, height: h)
    }
}

public enum OutputPreset: String, CaseIterable, Identifiable, Sendable {
    case scale, square, portrait, vertical, fhd, qhd, uhd, custom
    public var id: String { rawValue }
    public var size: PixelSize? {
        switch self {
        case .scale, .custom: return nil
        case .square: return PixelSize(width: 1080, height: 1080)
        case .portrait: return PixelSize(width: 1080, height: 1350)
        case .vertical: return PixelSize(width: 1080, height: 1920)
        case .fhd: return PixelSize(width: 1920, height: 1080)
        case .qhd: return PixelSize(width: 2560, height: 1440)
        case .uhd: return PixelSize(width: 3840, height: 2160)
        }
    }
}

public enum AspectRatio: String, CaseIterable, Identifiable, Sendable {
    case free, original
    case square = "1:1", landscape = "4:3", upright = "3:4", photo = "3:2", portrait = "2:3"
    case social = "4:5", wide = "16:9", vertical = "9:16"
    public var id: String { rawValue }

    func dimensions(original: PixelSize) -> PixelSize? {
        switch self {
        case .free: return nil
        case .original: return original
        case .square: return PixelSize(width: 1, height: 1)
        case .landscape: return PixelSize(width: 4, height: 3)
        case .upright: return PixelSize(width: 3, height: 4)
        case .photo: return PixelSize(width: 3, height: 2)
        case .portrait: return PixelSize(width: 2, height: 3)
        case .social: return PixelSize(width: 4, height: 5)
        case .wide: return PixelSize(width: 16, height: 9)
        case .vertical: return PixelSize(width: 9, height: 16)
        }
    }
}

public struct FramingSettings: Sendable {
    public var preset: OutputPreset = .scale
    public var aspectRatio: AspectRatio = .free
    public var customWidth: String = "1920"
    public var customHeight: String = "1080"

    public init() {}

    private func fixedOutput() throws -> PixelSize? {
        guard preset == .custom else { return preset.size }
        guard let width = Int(customWidth), let height = Int(customHeight), width > 0, height > 0 else {
            throw PixelLiftError.invalidOutputSize
        }
        try ImageLimits.check(width: width, height: height)
        return PixelSize(width: width, height: height)
    }

    public func crop(in source: PixelSize, selection: CropSelection) throws -> PixelCrop {
        try ImageLimits.check(width: source.width, height: source.height)
        let bounds = selection.pixels(in: source)
        let output = try fixedOutput()
        guard let aspect = output ?? aspectRatio.dimensions(original: source) else { return bounds }
        return bounds.fit(aspect, wholeRatio: output == nil)
    }

    public func plan(in source: PixelSize, selection: CropSelection, scale: UpscaleScale) throws -> FramingPlan {
        let bounds = try crop(in: source, selection: selection)
        let fixed = try fixedOutput()
        return try FramingPlan(crop: bounds, output: fixed ?? bounds.size.scaled(scale), scale: scale, fixedSize: fixed != nil)
    }
}

public struct FramingPlan: Sendable, Equatable {
    public let crop: PixelCrop
    public let output: PixelSize
    public let scale: UpscaleScale
    public let fixedSize: Bool
    public var filenameSuffix: String { fixedSize ? "\(output.width)x\(output.height)" : "\(scale.rawValue)x" }

    public static func scaled(_ size: PixelSize, by scale: UpscaleScale) throws -> FramingPlan {
        try FramingSettings().plan(in: size, selection: .full, scale: scale)
    }

    public func cloudScale() throws -> UpscaleScale {
        guard fixedSize else { return scale }
        var best: UpscaleScale?
        for candidate in UpscaleScale.allCases {
            guard let native = try? crop.size.scaled(candidate) else { break }
            best = candidate
            if native.width >= output.width && native.height >= output.height { break }
        }
        guard let best else { throw PixelLiftError.dimensionsTooLarge }
        return best
    }
}
