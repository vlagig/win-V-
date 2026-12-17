import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Перетворення будь-якого зображення (PNG, TIFF, JPEG, HEIC, GIF, BMP…) у PNG через ImageIO.
enum ImageProcessor {
    struct Result {
        let pngData: Data
        let pixelSize: CGSize
    }

    /// Максимальний розмір вихідних даних, які ми взагалі намагаємось обробити.
    static let maxInputBytes = 60 * 1024 * 1024

    static func makePNG(from data: Data) -> Result? {
        guard !data.isEmpty, data.count <= maxInputBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return makePNG(from: source)
    }

    static func makePNG(fromFile url: URL) -> Result? {
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > maxInputBytes {
            return nil
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return makePNG(from: source)
    }

    private static func makePNG(from source: CGImageSource) -> Result? {
        guard CGImageSourceGetCount(source) > 0 else { return nil }

        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        // Зберігаємо орієнтацію/метадані (важливо для фото з iPhone).
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { return nil }

        return Result(pngData: output as Data, pixelSize: CGSize(width: image.width, height: image.height))
    }

    /// Чи є файл зображенням (за розширенням / UTType).
    static func isImageFile(_ url: URL) -> Bool {
        if let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType {
            return type.conforms(to: .image)
        }
        if let type = UTType(filenameExtension: url.pathExtension) {
            return type.conforms(to: .image)
        }
        return false
    }
}
