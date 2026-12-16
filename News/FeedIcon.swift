import SwiftUI

struct FeedIcon: View {
    let urls: [URL]
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "globe").font(.title3).foregroundStyle(.secondary)
            }
        }
        .frame(width: 28, height: 28)
        .background(Color(.tertiarySystemFill))
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: urls) {
            image = nil
            let icon = await Self.load(urls) { try await URLSession.shared.data(for: $0) }
            if !Task.isCancelled { image = icon }
        }
    }

    static func load(_ urls: [URL], fetch: (URLRequest) async throws -> (Data, URLResponse)) async -> UIImage? {
        for url in urls {
            guard !Task.isCancelled else { break }
            let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 5)
            guard let (data, response) = try? await fetch(request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            if let icon = UIImage(data: data) { return icon }
        }
        return nil
    }
}
