import BitwardenResources
import SwiftUI

// MARK: - VaultItemDecorativeImageView

// MARK: - CipherIconAsyncImage

/// `AsyncImage` replacement that fetches through `CipherIconImageLoader` so requests carry the
/// user's mTLS client certificate. `content` draws a loaded image (the Pass-Y row tile puts it on a neutral tile).
struct CipherIconAsyncImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let content: (UIImage) -> Content
    let placeholder: () -> Placeholder

    @SwiftUI.State private var image: UIImage?

    init(
        url: URL?,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
    ) {
        self.init(url: url, uiImageContent: { content(Image(uiImage: $0)) }, placeholder: placeholder)
    }

    /// Creates the image with content drawn from the loaded `UIImage` (e.g. to look at its pixels).
    init(
        url: URL?,
        @ViewBuilder uiImageContent: @escaping (UIImage) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
    ) {
        self.url = url
        content = uiImageContent
        self.placeholder = placeholder
        // A cache hit is shown in the first frame (no placeholder flash, no state change after appearing).
        _image = SwiftUI.State(initialValue: url.flatMap { CipherIconImageLoader.shared.cachedImage(for: $0) })
    }

    /// Task managing the current image load, cancelled and restarted when the URL changes.
    @SwiftUI.State private var loadTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let image {
                content(image)
                    .accessibilityHidden(true)
            } else {
                placeholder()
            }
        }
        .onAppear { if image == nil { startLoadingImage(from: url) } }
        .onChange(of: url) { newUrl in startLoadingImage(from: newUrl) }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
        }
    }

    /// Cancels any in-flight load and starts a new image load for the given URL.
    ///
    /// - Parameter imageUrl: The URL to load the image from, or `nil` to clear the displayed image.
    private func startLoadingImage(from imageUrl: URL?) {
        loadTask?.cancel()
        loadTask = Task {
            guard let imageUrl else { image = nil; return }
            image = await CipherIconImageLoader.shared.loadImage(from: imageUrl)
        }
    }
}

// MARK: - ItemLetterIcon
