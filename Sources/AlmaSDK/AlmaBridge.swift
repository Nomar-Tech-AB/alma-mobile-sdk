import Foundation

/// A message the chat page posts through `window.webkit.messageHandlers.alma`.
enum AlmaBridgeMessage: Equatable {
    case ready
    case close
    case openURL(URL)
    case error(AlmaBridgeError)

    static let handlerName = "alma"

    /// Parses the body WebKit hands over (a dictionary for a JS object). Unknown or
    /// malformed messages return `nil`.
    static func parse(_ body: Any) -> AlmaBridgeMessage? {
        guard let object = body as? [String: Any], let type = object["type"] as? String else {
            return nil
        }
        switch type {
        case "ready":
            return .ready
        case "close":
            return .close
        case "open-url":
            guard let string = object["url"] as? String, let url = URL(string: string) else { return nil }
            return .openURL(url)
        case "error":
            guard let code = object["code"] as? String else { return nil }
            return .error(AlmaBridgeError(code: code))
        default:
            return nil
        }
    }
}

enum AlmaBridgeError: Equatable {
    case appKeyInvalid
    case widgetUnavailable
    case tokenExpired
    case network
    case unknown(String)

    init(code: String) {
        switch code {
        case "app_key_invalid": self = .appKeyInvalid
        case "widget_unavailable": self = .widgetUnavailable
        case "token_expired": self = .tokenExpired
        case "network": self = .network
        default: self = .unknown(code)
        }
    }
}
