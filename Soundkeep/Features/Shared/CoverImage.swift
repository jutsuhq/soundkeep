import PhotosUI
import SwiftUI
import UIKit

enum CoverImage {
    /// A picked photo as a JPEG no larger than 600 px, the size every cover is stored at.
    static func jpeg(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 600 / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.jpegData(compressionQuality: 0.8)
    }

    static func load(_ item: PhotosPickerItem) async -> Data? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return jpeg(from: data)
    }
}

/// A square cover with a small pencil badge, so it reads as something to tap.
struct EditableCover<Placeholder: View>: View {
    let data: Data?
    let size: CGFloat
    @ViewBuilder var placeholder: Placeholder

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "pencil")
                .font(.system(size: size * 0.16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size * 0.3, height: size * 0.3)
                .background(.black.opacity(0.55), in: .circle)
                .offset(x: size * 0.06, y: size * 0.06)
        }
    }
}
