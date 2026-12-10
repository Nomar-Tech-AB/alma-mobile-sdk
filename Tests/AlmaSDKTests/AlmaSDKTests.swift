import XCTest
@testable import AlmaSDK

private final class MemoryStore: AlmaSecretStore {
    var value: String?
    func read() -> String? { value }
    func write(_ value: String) { self.value = value }
    func delete() { value = nil }
}

private let key = "alma_app_mockmockmockmockmockmockmockmock"

private func builder(base: String = "https://alma-widget.vercel.app", publicId: String = "wid_123") -> AlmaRequestBuilder {
    AlmaRequestBuilder(
        configuration: AlmaConfiguration(publicId: publicId, appKey: key, baseURL: URL(string: base)!),
        sdkVersion: "9.9.9"
    )
}

final class Base64URLTests: XCTestCase {
    func testNoPaddingAndUrlSafeAlphabet() {
        // 0xfb 0xff 0xfe encodes to "+//+" in standard base64.
        XCTAssertEqual(Base64URL.encode(Data([0xfb, 0xff, 0xfe])), "-__-")
        XCTAssertEqual(Base64URL.encode(Data("a".utf8)), "YQ")
        XCTAssertEqual(Base64URL.encode(Data("ab".utf8)), "YWI")
        XCTAssertEqual(Base64URL.encode(Data()), "")
    }

    func testRoundTrip() {
        for text in ["", "a", "åäö ✓ 日本語", String(repeating: "x", count: 1000)] {
            let encoded = Base64URL.encode(Data(text.utf8))
            XCTAssertFalse(encoded.contains("="))
            XCTAssertEqual(Base64URL.decode(encoded).flatMap { String(data: $0, encoding: .utf8) }, text)
        }
    }
}

final class UserHeaderTests: XCTestCase {
    private func decode(_ header: String?) -> [String: String]? {
        guard let header, let data = Base64URL.decode(header) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
    }

    func testOmitsNilAndEmptyFields() {
        let header = AlmaUser(name: "Anna", email: nil, phone: "  ").headerValue
        XCTAssertEqual(decode(header), ["name": "Anna"])
    }

    func testNoHeaderWhenEmpty() {
        XCTAssertNil(AlmaUser(name: nil, email: nil, phone: nil).headerValue)
        XCTAssertNil(AlmaUser(name: "", email: " ", phone: "\n").headerValue)
    }

    func testUtf8AndAllFields() {
        let header = AlmaUser(name: "Åsa Öberg", email: "asa@example.se", phone: "+46700000000").headerValue
        XCTAssertEqual(decode(header), ["name": "Åsa Öberg", "email": "asa@example.se", "phone": "+46700000000"])
        XCTAssertFalse(header!.contains("="))
    }

    func testFieldsCappedAt200() {
        let long = String(repeating: "a", count: 500)
        let decoded = decode(AlmaUser(name: long, email: nil, phone: nil).headerValue)
        XCTAssertEqual(decoded?["name"]?.count, 200)
    }

    func testCapDoesNotSplitEmoji() {
        // 150 emoji = 300 UTF-16 units; the cap keeps whole characters, at most 200 units.
        let emoji = String(repeating: "😀", count: 150)
        let name = decode(AlmaUser(name: emoji, email: nil, phone: nil).headerValue)?["name"]
        XCTAssertEqual(name?.utf16.count, 200)
        XCTAssertEqual(name?.count, 100)
    }
}

final class RequestBuilderTests: XCTestCase {
    func testUrl() {
        let url = builder().url(theme: .system)!
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "alma-widget.vercel.app")
        XCTAssertEqual(url.path, "/m/wid_123")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(items.map(\.name), ["platform", "sdk", "theme"])
        XCTAssertEqual(items.map(\.value), ["ios", "9.9.9", "system"])
    }

    func testThemeValues() {
        for theme in [AlmaTheme.light, .dark, .system] {
            XCTAssertTrue(builder().url(theme: theme)!.absoluteString.hasSuffix("theme=\(theme.rawValue)"))
        }
    }

    func testBaseURLWithPortAndTrailingSlash() {
        let url = builder(base: "http://localhost:3010/").url(theme: .light)!
        XCTAssertEqual(url.absoluteString, "http://localhost:3010/m/wid_123?platform=ios&sdk=9.9.9&theme=light")
    }

    func testPublicIdIsPathEncoded() {
        let url = builder(publicId: "a b/c").pageURL!
        XCTAssertEqual(url.absoluteString, "https://alma-widget.vercel.app/m/a%20b%2Fc")
    }

    func testHeaders() {
        let user = AlmaUser(name: "Anna", email: "anna@example.se", phone: nil)
        let request = builder().request(visitorId: String(repeating: "a", count: 32), user: user, theme: .system)!
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Alma-App-Key"), key)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Alma-Visitor"), String(repeating: "a", count: 32))
        XCTAssertNotNil(request.value(forHTTPHeaderField: "X-Alma-User"))
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        // The app key and user never go in the URL.
        XCTAssertFalse(request.url!.absoluteString.contains("alma_app_"))
        XCTAssertFalse(request.url!.absoluteString.contains("anna"))
    }

    func testNoUserHeaderWithoutUser() {
        let request = builder().request(visitorId: String(repeating: "b", count: 32), user: nil, theme: .system)!
        XCTAssertNil(request.value(forHTTPHeaderField: "X-Alma-User"))
    }

    func testChatPageDetection() {
        let b = builder()
        XCTAssertTrue(b.isChatPage(URL(string: "https://alma-widget.vercel.app/m/wid_123?platform=ios")!))
        XCTAssertTrue(b.isChatPage(URL(string: "https://ALMA-widget.vercel.app/m/other")!))
        XCTAssertTrue(b.isChatPage(URL(string: "https://alma-widget.vercel.app:443/m/x")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://alma-widget.vercel.app/")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://alma-widget.vercel.app/c/token")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://alma-widget.vercel.app/mx/1")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://evil.example.com/m/wid_123")!))
        XCTAssertFalse(b.isChatPage(URL(string: "http://alma-widget.vercel.app/m/wid_123")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://alma-widget.vercel.app.evil.com/m/x")!))
        XCTAssertFalse(b.isChatPage(URL(string: "https://alma-widget.vercel.app:8443/m/x")!))
    }

    func testChatPageDetectionLocalhostPort() {
        let b = builder(base: "http://localhost:3010")
        XCTAssertTrue(b.isChatPage(URL(string: "http://localhost:3010/m/x")!))
        XCTAssertFalse(b.isChatPage(URL(string: "http://localhost:3011/m/x")!))
    }
}

final class URLPolicyTests: XCTestCase {
    func testAllowList() {
        for allowed in ["http://a.se", "https://a.se/x?y=1", "HTTPS://a.se", "mailto:a@b.se", "tel:+46700000000"] {
            XCTAssertTrue(AlmaURLPolicy.canOpenExternally(URL(string: allowed)!), allowed)
        }
        for blocked in ["javascript:alert(1)", "file:///etc/passwd", "sms:+46700000000", "itms-apps://x",
                        "myapp://deeplink", "data:text/html,hi", "about:blank", "/relative"] {
            XCTAssertFalse(AlmaURLPolicy.canOpenExternally(URL(string: blocked)!), blocked)
        }
    }
}

final class BridgeMessageTests: XCTestCase {
    func testParsesKnownMessages() {
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "ready"]), .ready)
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "close"]), .close)
        XCTAssertEqual(
            AlmaBridgeMessage.parse(["type": "open-url", "url": "https://nomar.se"]),
            .openURL(URL(string: "https://nomar.se")!)
        )
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "error", "code": "token_expired"]), .error(.tokenExpired))
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "error", "code": "app_key_invalid"]), .error(.appKeyInvalid))
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "error", "code": "widget_unavailable"]), .error(.widgetUnavailable))
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "error", "code": "network"]), .error(.network))
        XCTAssertEqual(AlmaBridgeMessage.parse(["type": "error", "code": "boom"]), .error(.unknown("boom")))
    }

    func testIgnoresMalformedMessages() {
        XCTAssertNil(AlmaBridgeMessage.parse("ready"))
        XCTAssertNil(AlmaBridgeMessage.parse(["type": 1]))
        XCTAssertNil(AlmaBridgeMessage.parse(["kind": "ready"]))
        XCTAssertNil(AlmaBridgeMessage.parse(["type": "unknown"]))
        XCTAssertNil(AlmaBridgeMessage.parse(["type": "open-url"]))
        XCTAssertNil(AlmaBridgeMessage.parse(["type": "open-url", "url": 5]))
        XCTAssertNil(AlmaBridgeMessage.parse(["type": "error"]))
        XCTAssertNil(AlmaBridgeMessage.parse(NSNull()))
    }
}

final class VisitorIdentityTests: XCTestCase {
    func testFormat() {
        let id = VisitorIdentity(store: MemoryStore()).visitorId
        XCTAssertEqual(id.count, 32)
        XCTAssertTrue(VisitorIdentity.isValid(id))
        XCTAssertEqual(id, id.lowercased())
        XCTAssertFalse(id.contains("-"))
    }

    func testValidation() {
        XCTAssertFalse(VisitorIdentity.isValid(""))
        XCTAssertFalse(VisitorIdentity.isValid(String(repeating: "A", count: 32)))
        XCTAssertFalse(VisitorIdentity.isValid(String(repeating: "g", count: 32)))
        XCTAssertFalse(VisitorIdentity.isValid(String(repeating: "a", count: 31)))
        XCTAssertTrue(VisitorIdentity.isValid("0123456789abcdef0123456789abcdef"))
    }

    func testPersistsAcrossInstances() {
        let store = MemoryStore()
        let first = VisitorIdentity(store: store).visitorId
        XCTAssertEqual(VisitorIdentity(store: store).visitorId, first)
        XCTAssertEqual(store.value, first)
    }

    func testInvalidStoredValueIsReplaced() {
        let store = MemoryStore()
        store.value = "not-a-visitor-id"
        let id = VisitorIdentity(store: store).visitorId
        XCTAssertTrue(VisitorIdentity.isValid(id))
        XCTAssertEqual(store.value, id)
    }

    func testResetMakesNewId() {
        let store = MemoryStore()
        let identity = VisitorIdentity(store: store)
        let first = identity.visitorId
        let second = identity.reset()
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(identity.visitorId, second)
        XCTAssertEqual(store.value, second)
    }

    func testKeychainRoundTrip() throws {
        let store = KeychainSecretStore(service: "se.nomar.alma.tests", account: UUID().uuidString)
        store.write("0123456789abcdef0123456789abcdef")
        try XCTSkipIf(store.read() == nil, "Keychain not available in this test host")
        XCTAssertEqual(store.read(), "0123456789abcdef0123456789abcdef")
        store.write("fedcba9876543210fedcba9876543210")
        XCTAssertEqual(store.read(), "fedcba9876543210fedcba9876543210")
        store.delete()
        XCTAssertNil(store.read())
    }
}

final class ClientTests: XCTestCase {
    func testRequestUsesIdentityAndUser() {
        let store = MemoryStore()
        var user: AlmaUser? = AlmaUser(name: "Anna", email: nil, phone: nil)
        let client = AlmaClient(
            configuration: AlmaConfiguration(publicId: "p", appKey: key, baseURL: Alma.defaultBaseURL),
            identity: VisitorIdentity(store: store),
            user: { user }
        )
        let first = client.makeRequest()!
        XCTAssertEqual(first.value(forHTTPHeaderField: "X-Alma-Visitor"), store.value)
        XCTAssertNotNil(first.value(forHTTPHeaderField: "X-Alma-User"))
        user = nil
        XCTAssertNil(client.makeRequest()!.value(forHTTPHeaderField: "X-Alma-User"))
    }
}

final class PreloadSlotTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func key(
        base: String = "https://alma-widget.vercel.app", id: String = "wid_123",
        visitor: String = "a", user: String? = nil, theme: AlmaTheme = .system
    ) -> AlmaPreloadKey {
        AlmaPreloadKey(
            configuration: AlmaConfiguration(publicId: id, appKey: key_, baseURL: URL(string: base)!),
            visitorId: visitor, userHeader: user, theme: theme
        )
    }
    private let key_ = "alma_app_mockmockmockmockmockmockmockmock"

    func testTakeReturnsMatchingFreshPageOnce() {
        var slot = AlmaPreloadSlot<String>()
        slot.store("page", key: key(), startedAt: t0)
        XCTAssertEqual(slot.take(key: key(), now: t0.addingTimeInterval(30)), "page")
        XCTAssertTrue(slot.isEmpty)
        XCTAssertNil(slot.take(key: key(), now: t0.addingTimeInterval(31)))
    }

    func testStalePageIsDiscarded() {
        var slot = AlmaPreloadSlot<String>()
        slot.store("page", key: key(), startedAt: t0)
        XCTAssertNil(slot.take(key: key(), now: t0.addingTimeInterval(10 * 60)))
        XCTAssertTrue(slot.isEmpty)
    }

    func testJustUnderTenMinutesIsUsed() {
        var slot = AlmaPreloadSlot<String>()
        slot.store("page", key: key(), startedAt: t0)
        XCTAssertEqual(slot.take(key: key(), now: t0.addingTimeInterval(10 * 60 - 1)), "page")
    }

    func testChangedConfigurationUserVisitorOrThemeDoesNotMatch() {
        let changed = [
            key(base: "http://localhost:3003"), key(id: "wid_other"), key(visitor: "b"),
            key(user: "dXNlcg"), key(theme: .dark)
        ]
        for other in changed {
            var slot = AlmaPreloadSlot<String>()
            slot.store("page", key: key(), startedAt: t0)
            XCTAssertNil(slot.take(key: other, now: t0), "\(other)")
            XCTAssertTrue(slot.isEmpty)
        }
    }

    func testFailedPageIsNotUsed() {
        var slot = AlmaPreloadSlot<String>()
        slot.store("page", key: key(), startedAt: t0)
        XCTAssertNil(slot.take(key: key(), now: t0, isUsable: { _ in false }))
        XCTAssertTrue(slot.isEmpty)
    }

    func testStoreReturnsReplacedPageAndDiscardEmpties() {
        var slot = AlmaPreloadSlot<String>()
        XCTAssertNil(slot.store("one", key: key(), startedAt: t0))
        XCTAssertEqual(slot.store("two", key: key(), startedAt: t0), "one")
        XCTAssertEqual(slot.discard(), "two")
        XCTAssertTrue(slot.isEmpty)
    }

    func testClientKeyFollowsUserAndVisitor() {
        let store = MemoryStore()
        let identity = VisitorIdentity(store: store)
        var user: AlmaUser?
        let client = AlmaClient(
            configuration: AlmaConfiguration(publicId: "wid_123", appKey: key_, baseURL: Alma.defaultBaseURL),
            identity: identity, user: { user }
        )
        let anonymous = client.preloadKey()
        XCTAssertEqual(anonymous, client.preloadKey())
        user = AlmaUser(name: "Anna", email: nil, phone: nil)
        XCTAssertNotEqual(anonymous, client.preloadKey())
        user = nil
        identity.reset()
        XCTAssertNotEqual(anonymous, client.preloadKey())
    }
}

#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

final class ChatPageTests: XCTestCase {
    func testParsesCSSColors() {
        func rgb(_ css: String) -> [CGFloat]? {
            guard let color = AlmaChatViewController.parseCSSColor(css) else { return nil }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b].map { ($0 * 255).rounded() }
        }
        XCTAssertEqual(rgb("rgb(255, 255, 255)"), [255, 255, 255])
        XCTAssertEqual(rgb("rgba(10, 10, 10, 1)"), [10, 10, 10])
        XCTAssertEqual(rgb("color(srgb 1 0 0.5)"), [255, 0, 128])
        XCTAssertNil(rgb("rgba(0, 0, 0, 0)"))
        XCTAssertNil(rgb("transparent"))
    }

    @MainActor
    func testAccessoryBarRemovalIsSafeAndRepeatable() {
        let webView = WKWebView(frame: .zero)
        // On current iOS the private content view exists right after creation.
        let first = AlmaInputAccessory.removeBar(from: webView)
        XCTAssertTrue(first)
        XCTAssertEqual(AlmaInputAccessory.removeBar(from: webView), first)
        if first {
            let content = webView.scrollView.subviews.first { NSStringFromClass(type(of: $0)).hasPrefix("AlmaNoAccessory_") }
            XCTAssertNil(content?.inputAccessoryView)
        }
    }
}
#endif
