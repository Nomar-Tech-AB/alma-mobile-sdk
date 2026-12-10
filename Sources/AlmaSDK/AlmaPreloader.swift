import Foundation

/// What a preloaded page was built for. A page is only reused when the key still matches.
struct AlmaPreloadKey: Equatable {
    let configuration: AlmaConfiguration
    let visitorId: String
    /// The `X-Alma-User` header value, or `nil` without a user.
    let userHeader: String?
    let theme: AlmaTheme
}

/// One slot holding a preloaded page, with the rules for handing it out. Pure logic, so
/// the rules can be tested without a web view.
struct AlmaPreloadSlot<Page> {
    /// A preloaded page is not used when it was started this long ago.
    static var maxAge: TimeInterval { 10 * 60 }

    private var entry: (page: Page, key: AlmaPreloadKey, startedAt: Date)?

    var isEmpty: Bool { entry == nil }

    func peekKey() -> AlmaPreloadKey? { entry?.key }

    func startedAt() -> Date? { entry?.startedAt }

    /// Stores `page`; returns the page it replaced, if any.
    @discardableResult
    mutating func store(_ page: Page, key: AlmaPreloadKey, startedAt: Date) -> Page? {
        let old = entry?.page
        entry = (page, key, startedAt)
        return old
    }

    /// Hands out the page when the key matches, it is younger than `maxAge` and
    /// `isUsable` agrees. Always empties the slot: a page is used once, and a page that
    /// does not fit is no use later either.
    mutating func take(key: AlmaPreloadKey, now: Date, isUsable: (Page) -> Bool = { _ in true }) -> Page? {
        guard let entry else { return nil }
        self.entry = nil
        guard entry.key == key,
              now.timeIntervalSince(entry.startedAt) < Self.maxAge,
              now >= entry.startedAt,
              isUsable(entry.page) else { return nil }
        return entry.page
    }

    /// Empties the slot; returns the page that was in it.
    @discardableResult
    mutating func discard() -> Page? {
        defer { entry = nil }
        return entry?.page
    }
}

#if canImport(UIKit) && canImport(WebKit)
import UIKit

/// Keeps the one preloaded chat page. Main thread only, except `discardFromAnyThread()`.
final class AlmaPreloader {
    static let shared = AlmaPreloader()

    private var slot = AlmaPreloadSlot<AlmaWebPage>()
    private var memoryObserver: NSObjectProtocol?

    private init() {
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.discard()
        }
    }

    var hasPage: Bool { !slot.isEmpty }

    /// Starts loading the chat page off screen. Does nothing when an equivalent, recent,
    /// healthy page is already held.
    func preload(client: AlmaClient, theme: AlmaTheme, now: Date = Date()) {
        let key = client.preloadKey(theme: theme)
        if slot.peekKey() == key, let started = slot.startedAt(),
           now.timeIntervalSince(started) < AlmaPreloadSlot<AlmaWebPage>.maxAge {
            return
        }
        guard let request = client.makeRequest(theme: theme) else { return }
        let page = AlmaWebPage(client: client)
        page.load(request)
        slot.store(page, key: key, startedAt: now)?.invalidate()
        Alma.log("preloading")
    }

    /// The preloaded page for exactly this client and theme, or `nil` (the caller then
    /// loads fresh). The slot is empty afterwards either way.
    func take(client: AlmaClient, theme: AlmaTheme, now: Date = Date()) -> AlmaWebPage? {
        let key = client.preloadKey(theme: theme)
        let held = slot.peekKey() != nil
        let page = slot.take(key: key, now: now) { !$0.hasFailed }
        if held && page == nil { Alma.log("preloaded page not usable, loading fresh") }
        return page
    }

    func discard() {
        slot.discard()?.invalidate()
    }

    /// For `configure`, `setUser` and `clearUser`, which may run on any thread.
    static func discardFromAnyThread() {
        if Thread.isMainThread {
            shared.discard()
        } else {
            DispatchQueue.main.async { shared.discard() }
        }
    }
}
#endif
