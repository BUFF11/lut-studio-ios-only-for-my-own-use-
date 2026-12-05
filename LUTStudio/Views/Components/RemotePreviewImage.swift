import SwiftUI
import UIKit

final class RemoteImageCache {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSURL, UIImage>()

    private init() {
        cache.countLimit = 120
    }

    func image(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func set(_ image: UIImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }
}

struct RemotePreviewImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    @State private var loadedImage: UIImage?
    @State private var isLoading = false

    var body: some View {
        Group {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder
                    .overlay {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        }
                    }
            }
        }
        .task(id: url) {
            await loadIfNeeded()
        }
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [Color(white: 0.16), Color(white: 0.10)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(.secondary.opacity(0.5))
        )
    }

    private func loadIfNeeded() async {
        guard let url else {
            loadedImage = nil
            return
        }
        if let cached = RemoteImageCache.shared.image(for: url) {
            loadedImage = cached
            return
        }

        isLoading = true
        defer { isLoading = false }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.panasonicshuma.cn/", forHTTPHeaderField: "Referer")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            if let uiImage = UIImage(data: data) {
                RemoteImageCache.shared.set(uiImage, for: url)
                loadedImage = uiImage
            }
        } catch {
            // Keep placeholder silently on image failure
        }
    }
}
