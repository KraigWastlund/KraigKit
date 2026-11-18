import Foundation

public enum ShareFormat: String, Sendable, Equatable {
    /// Messages rich bubble. The card image rides in link metadata, not as a second attachment.
    case richLink
    /// 9:16 still for Stories or TikTok.
    case verticalImage
    /// 9:16 clip when the app supplied one.
    case verticalClip
    /// Wide card plus the caption and link as text.
    case cardAndText
    /// Full-resolution card. The link is copied alongside it.
    case cardImage
}

public enum ShareLinkPlacement: String, Sendable, Equatable {
    case metadata
    case caption
    case sticker
    case pasteboard
    case copiedWithImage
}

public struct ShareRoute: Sendable, Equatable {
    public var destination: ShareDestination
    public var format: ShareFormat
    public var linkPlacement: ShareLinkPlacement
    public var campaignToken: String

    public init(
        destination: ShareDestination,
        format: ShareFormat,
        linkPlacement: ShareLinkPlacement,
        campaignToken: String
    ) {
        self.destination = destination
        self.format = format
        self.linkPlacement = linkPlacement
        self.campaignToken = campaignToken
    }
}

/// Labels for the custom share rows. Defaults are the destination names, not app marketing copy.
public struct ShareActivityTitles: Sendable, Equatable {
    public var instagramStory: String
    public var facebookStory: String
    public var tiktok: String

    public init(
        instagramStory: String = "Instagram Story",
        facebookStory: String = "Facebook Story",
        tiktok: String = "TikTok"
    ) {
        self.instagramStory = instagramStory
        self.facebookStory = facebookStory
        self.tiktok = tiktok
    }
}

/// Meta app id for the Stories URL schemes. Nil hides those rows. The kit does not include one.
public struct ShareExternalApps: Sendable, Equatable {
    public var facebookAppID: String?

    public init(facebookAppID: String? = nil) {
        self.facebookAppID = facebookAppID
    }
}

public enum ShareActivityAvailability {
    public static func offersInstagramStories(facebookAppID: String?, canOpenStories: Bool) -> Bool {
        guard let facebookAppID else { return false }
        return !facebookAppID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && canOpenStories
    }

    public static func offersFacebookStories(facebookAppID: String?, canOpenStories: Bool) -> Bool {
        offersInstagramStories(facebookAppID: facebookAppID, canOpenStories: canOpenStories)
    }

    public static func offersTikTok(canOpenTikTok: Bool) -> Bool {
        canOpenTikTok
    }
}

public enum ShareRouter {
    public static let instagramStoriesActivity = "com.kraigkit.share.instagram-stories"
    public static let facebookStoriesActivity = "com.kraigkit.share.facebook-stories"
    public static let tiktokActivity = "com.kraigkit.share.tiktok"

    public static func destination(forActivityType activityType: String?) -> ShareDestination {
        guard let activityType, !activityType.isEmpty else { return .other }
        let value = activityType.lowercased()
        switch value {
        case "com.apple.uikit.activity.message", "com.apple.mobilesms":
            return .messages
        case "com.apple.uikit.activity.mail":
            return .mail
        case "com.apple.uikit.activity.posttotwitter":
            return .x
        case "com.apple.uikit.activity.savetocameraroll":
            return .photos
        case "com.apple.uikit.activity.copytopasteboard":
            return .copy
        case instagramStoriesActivity:
            return .instagramStories
        case facebookStoriesActivity:
            return .facebookStories
        case tiktokActivity:
            return .tiktok
        default:
            break
        }
        if value.contains("whatsapp") { return .whatsApp }
        if value.contains("tweetie2") { return .x }
        if value.contains("barcelona") { return .threads }
        if value.contains("tinyspeck") { return .slack }
        if value.contains("instagram") { return .instagramStories }
        if value.contains("tiktok") || value.contains("musically") || value.contains("ugc.ame") { return .tiktok }
        if value.contains("facebook-stories") || value.contains("facebook.stories") { return .facebookStories }
        return .other
    }

    public static func route(for destination: ShareDestination, hasVerticalClip: Bool) -> ShareRoute {
        let format: ShareFormat
        let placement: ShareLinkPlacement
        switch destination {
        case .messages:
            format = .richLink
            placement = .metadata
        case .instagramStories, .facebookStories:
            format = hasVerticalClip ? .verticalClip : .verticalImage
            placement = .sticker
        case .tiktok:
            format = hasVerticalClip ? .verticalClip : .verticalImage
            placement = .pasteboard
        case .x, .threads, .whatsApp, .mail, .slack:
            format = .cardAndText
            placement = .caption
        case .photos, .copy:
            format = .cardImage
            placement = .copiedWithImage
        case .other:
            format = .cardAndText
            placement = .caption
        }
        return ShareRoute(
            destination: destination,
            format: format,
            linkPlacement: placement,
            campaignToken: destination.campaignToken
        )
    }

    /// Messages, Mail, and unknown system activities receive the file.
    /// Stories, TikTok, Photos, Copy, and the caption-card destinations do not.
    public static func offersFile(for destination: ShareDestination) -> Bool {
        switch destination {
        case .messages, .mail, .other:
            return true
        case .instagramStories, .facebookStories, .tiktok, .x, .threads, .whatsApp, .slack, .photos, .copy:
            return false
        }
    }
}

enum ShareEventLog {
    static func line(completed: Bool, destination: ShareDestination, format: ShareFormat, activityType: String?) -> String {
        let activity = sanitizedActivity(activityType)
        return "share completed \(completed) destination \(destination.rawValue) format \(format.rawValue) activity \(activity)"
    }

    static func sanitizedActivity(_ raw: String?) -> String {
        guard let raw else { return "unknown" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return "unknown" }
        // Keep a reverse-DNS activity identifier. Anything else, including an address
        // or a token, is dropped whole so filtering cannot leave a readable fragment.
        let isIdentifier = trimmed.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-" || scalar == "_"
        }
        return isIdentifier ? trimmed : "unknown"
    }
}
