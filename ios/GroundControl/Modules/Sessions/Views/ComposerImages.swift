import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PendingImage: Identifiable, Hashable, @unchecked Sendable {
    static let maxCount = 8
    static let maxEdge: CGFloat = 1568
    static let maxEncodedBytes = 4 * 1024 * 1024

    let id = UUID()
    let attachment: RemoteImageAttachment
    let thumbnail: UIImage

    static func == (lhs: PendingImage, rhs: PendingImage) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static func make(from data: Data) async -> PendingImage? {
        await Task.detached(priority: .userInitiated) { encode(data) }.value
    }

    static func restore(_ attachment: RemoteImageAttachment) async -> PendingImage? {
        await Task.detached(priority: .userInitiated) { decode(attachment) }.value
    }

    nonisolated private static func decode(_ attachment: RemoteImageAttachment) -> PendingImage? {
        guard let data = Data(base64Encoded: attachment.data), let image = UIImage(data: data) else { return nil }
        return PendingImage(attachment: attachment, thumbnail: thumbnail(image))
    }

    nonisolated private static func encode(_ data: Data) -> PendingImage? {
        guard let source = UIImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = min(1, maxEdge / max(source.size.width, source.size.height))
        let size = CGSize(width: (source.size.width * scale).rounded(), height: (source.size.height * scale).rounded())
        let transparent = hasAlpha(source)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !transparent
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        if transparent, let png = resized.pngData(), png.count <= maxEncodedBytes * 3 / 4 {
            return PendingImage(
                attachment: RemoteImageAttachment(mediaType: .png, data: png.base64EncodedString()),
                thumbnail: thumbnail(resized)
            )
        }
        for quality in [0.82, 0.6, 0.4] {
            guard let jpeg = resized.jpegData(compressionQuality: quality) else { continue }
            if jpeg.count <= maxEncodedBytes * 3 / 4 {
                return PendingImage(
                    attachment: RemoteImageAttachment(mediaType: .jpeg, data: jpeg.base64EncodedString()),
                    thumbnail: thumbnail(resized)
                )
            }
        }
        return nil
    }

    nonisolated private static func hasAlpha(_ image: UIImage) -> Bool {
        guard let info = image.cgImage?.alphaInfo else { return false }
        switch info {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly: return true
        default: return false
        }
    }

    nonisolated private static func thumbnail(_ image: UIImage) -> UIImage {
        let edge: CGFloat = 168
        let scale = min(1, edge / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

struct PastedImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            PastedImage(data: data)
        }
    }
}
