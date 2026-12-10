import Foundation

enum AlmaSDKInfo {
    static let version = "0.2.0"
}

/// Chat theme sent as the `theme` query parameter.
enum AlmaTheme: String {
    case light, dark, system
}

struct AlmaConfiguration: Equatable {
    static let defaultBaseURL = URL(string: "https://alma-widget.vercel.app")!

    let publicId: String
    let appKey: String
    let baseURL: URL
}

/// Builds the `GET {baseUrl}/m/{publicId}` request and decides which URLs belong to the page.
struct AlmaRequestBuilder {
    let configuration: AlmaConfiguration
    var sdkVersion: String = AlmaSDKInfo.version

    static let appKeyHeader = "X-Alma-App-Key"
    static let visitorHeader = "X-Alma-Visitor"
    static let userHeader = "X-Alma-User"

    /// Path prefix of the chat page, e.g. `/m/`.
    var pagePathPrefix: String {
        var base = configuration.baseURL.path
        while base.hasSuffix("/") { base.removeLast() }
        return base + "/m/"
    }

    var pageURL: URL? {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var segment = CharacterSet.urlPathAllowed
        segment.remove("/")
        let encodedId = configuration.publicId.addingPercentEncoding(withAllowedCharacters: segment)
            ?? configuration.publicId
        components.percentEncodedPath = pagePathPrefix + encodedId
        components.fragment = nil
        return components.url
    }

    func url(theme: AlmaTheme) -> URL? {
        guard var components = pageURL.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "platform", value: "ios"),
            URLQueryItem(name: "sdk", value: sdkVersion),
            URLQueryItem(name: "theme", value: theme.rawValue)
        ]
        return components.url
    }

    func request(visitorId: String, user: AlmaUser?, theme: AlmaTheme) -> URLRequest? {
        guard let url = url(theme: theme) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.setValue(configuration.appKey, forHTTPHeaderField: Self.appKeyHeader)
        request.setValue(visitorId, forHTTPHeaderField: Self.visitorHeader)
        if let value = user?.headerValue {
            request.setValue(value, forHTTPHeaderField: Self.userHeader)
        }
        return request
    }

    /// True when `url` is the chat page (same origin as the base URL, under `/m/`).
    func isChatPage(_ url: URL) -> Bool {
        let base = configuration.baseURL
        guard let scheme = url.scheme?.lowercased(), scheme == base.scheme?.lowercased(),
              let host = url.host?.lowercased(), host == base.host?.lowercased(),
              Self.effectivePort(url) == Self.effectivePort(base) else { return false }
        return url.path.hasPrefix(pagePathPrefix)
    }

    private static func effectivePort(_ url: URL) -> Int? {
        if let port = url.port { return port }
        switch url.scheme?.lowercased() {
        case "http": return 80
        case "https": return 443
        default: return nil
        }
    }
}

enum AlmaURLPolicy {
    static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    /// Only these schemes may be handed to the system.
    static func canOpenExternally(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return externalSchemes.contains(scheme)
    }
}
