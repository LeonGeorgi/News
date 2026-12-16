import SwiftUI

struct FeedIcon: View {
    let urls: [URL]
    var size: CGFloat = 28
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "globe").font(.system(size: size * 0.7)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(Color(.tertiarySystemFill))
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
        .task(id: urls) {
            image = nil
            let icon = await Self.load(urls) { try await URLSession.shared.data(for: $0) }
            if !Task.isCancelled { image = icon }
        }
    }

    static func load(_ urls: [URL], fetch: (URLRequest) async throws -> (Data, URLResponse)) async -> UIImage? {
        if let url = urls.first, url.scheme == "demo" {
            let letter = url.lastPathComponent as NSString
            let colors: [String:UIColor] = ["M":.systemRed,"S":.systemBlue,"W":.systemIndigo,"J":.systemPink,
                                             "T":.black,"E":.systemTeal,"D":.systemGreen]
            return UIGraphicsImageRenderer(size: CGSize(width: 60, height: 60)).image { _ in
                colors[letter as String]?.setFill()
                UIRectFill(CGRect(x: 0, y: 0, width: 60, height: 60))
                let attrs: [NSAttributedString.Key:Any] = [.font: UIFont.systemFont(ofSize: 42, weight: .heavy), .foregroundColor: UIColor.white]
                let size = letter.size(withAttributes: attrs)
                letter.draw(at: CGPoint(x: (60-size.width)/2, y: (60-size.height)/2), withAttributes: attrs)
            }
        }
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
