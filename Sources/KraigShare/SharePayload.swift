import Foundation

public enum ShareMediaKind: String, Sendable, Equatable {
    case none
    case card
    case verticalImage
    case verticalClip
}

/// What one destination receives. Image bytes are produced only for the format that destination uses.
public struct ShareBuiltItem: Sendable, Equatable {
    public var media: ShareMediaKind
    public var imageData: Data?
    public var clipURL: URL?
    public var text: String?
    public var url: URL?
    public var title: String
    public var usesLinkMetadata: Bool
    public var copiesLinkToPasteboard: Bool
    public var altText: String
    public var route: ShareRoute

    public init(
        media: ShareMediaKind,
        imageData: Data?,
        clipURL: URL?,
        text: String?,
        url: URL?,
        title: String,
        usesLinkMetadata: Bool,
        copiesLinkToPasteboard: Bool,
        altText: String,
        route: ShareRoute
    ) {
        self.media = media
        self.imageData = imageData
        self.clipURL = clipURL
        self.text = text
        self.url = url
        self.title = title
        self.usesLinkMetadata = usesLinkMetadata
        self.copiesLinkToPasteboard = copiesLinkToPasteboard
        self.altText = altText
        self.route = route
    }
}

/// Lazy share payload. Closures run only when a destination needs that format.
@MainActor
public struct SharePayload {
    public var title: String
    public var caption: String
    public var path: String
    public var altText: String
    public var cardImage: () -> Data?
    public var verticalImage: () -> Data?
    public var verticalClip: () -> URL?

    public init(
        title: String,
        caption: String,
        path: String,
        altText: String = "",
        cardImage: @escaping () -> Data? = { nil },
        verticalImage: @escaping () -> Data? = { nil },
        verticalClip: @escaping () -> URL? = { nil }
    ) {
        self.title = title
        self.caption = caption
        self.path = path
        self.altText = altText
        self.cardImage = cardImage
        self.verticalImage = verticalImage
        self.verticalClip = verticalClip
    }
}

@MainActor
public enum ShareItemBuilder {
    public static func build(
        payload: SharePayload,
        config: ShareLinkConfig,
        destination: ShareDestination
    ) -> ShareBuiltItem {
        let builder = ShareLinkBuilder(config: config)
        let wantsVertical = destination == .instagramStories || destination == .facebookStories || destination == .tiktok
        let clipURL = wantsVertical ? payload.verticalClip() : nil
        let route = ShareRouter.route(for: destination, hasVerticalClip: clipURL != nil)
        let url = builder.sharedURL(path: payload.path, destination: destination)
        let captionLine = builder.textFallback(caption: payload.caption, path: payload.path, destination: destination)

        switch route.format {
        case .richLink:
            let card = encoded(payload.cardImage(), altText: payload.altText)
            return item(
                media: card == nil ? .none : .card,
                imageData: card,
                clipURL: nil,
                text: nil,
                url: url,
                title: payload.title,
                usesLinkMetadata: true,
                copiesLinkToPasteboard: false,
                altText: payload.altText,
                route: route
            )
        case .verticalClip:
            return item(
                media: .verticalClip,
                imageData: nil,
                clipURL: clipURL,
                text: captionLine,
                url: url,
                title: payload.title,
                usesLinkMetadata: false,
                copiesLinkToPasteboard: true,
                altText: payload.altText,
                route: route
            )
        case .verticalImage:
            if let vertical = encoded(payload.verticalImage(), altText: payload.altText) {
                return item(
                    media: .verticalImage,
                    imageData: vertical,
                    clipURL: nil,
                    text: captionLine,
                    url: url,
                    title: payload.title,
                    usesLinkMetadata: false,
                    copiesLinkToPasteboard: route.linkPlacement == .pasteboard,
                    altText: payload.altText,
                    route: route
                )
            }
            let card = encoded(payload.cardImage(), altText: payload.altText)
            return item(
                media: card == nil ? .none : .card,
                imageData: card,
                clipURL: nil,
                text: captionLine,
                url: url,
                title: payload.title,
                usesLinkMetadata: false,
                copiesLinkToPasteboard: true,
                altText: payload.altText,
                route: route
            )
        case .cardAndText:
            let card = encoded(payload.cardImage(), altText: payload.altText)
            return item(
                media: card == nil ? .none : .card,
                imageData: card,
                clipURL: nil,
                text: captionLine,
                url: url,
                title: payload.title,
                usesLinkMetadata: false,
                copiesLinkToPasteboard: false,
                altText: payload.altText,
                route: route
            )
        case .cardImage:
            let card = encoded(payload.cardImage(), altText: payload.altText)
            return item(
                media: card == nil ? .none : .card,
                imageData: card,
                clipURL: nil,
                text: url?.absoluteString,
                url: url,
                title: payload.title,
                usesLinkMetadata: false,
                copiesLinkToPasteboard: true,
                altText: payload.altText,
                route: route
            )
        }
    }

    private static func encoded(_ data: Data?, altText: String) -> Data? {
        guard let data else { return nil }
        return ShareImageEncoding.pngDataByEmbeddingAltText(in: data, altText: altText)
    }

    private static func item(
        media: ShareMediaKind,
        imageData: Data?,
        clipURL: URL?,
        text: String?,
        url: URL?,
        title: String,
        usesLinkMetadata: Bool,
        copiesLinkToPasteboard: Bool,
        altText: String,
        route: ShareRoute
    ) -> ShareBuiltItem {
        ShareBuiltItem(
            media: media,
            imageData: imageData,
            clipURL: clipURL,
            text: text,
            url: url,
            title: title,
            usesLinkMetadata: usesLinkMetadata,
            copiesLinkToPasteboard: copiesLinkToPasteboard,
            altText: altText,
            route: route
        )
    }
}
