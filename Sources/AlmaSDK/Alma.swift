import Foundation

#if canImport(UIKit)
import UIKit

/// Alma support chat, shown full screen in a web view.
///
/// ```swift
/// Alma.configure(publicId: "…", appKey: "…")
/// Alma.setUser(name: "Anna", email: "anna@example.se")   // optional
/// Alma.open(from: viewController)
/// ```
///
/// ## Info.plist keys the host app needs
/// The chat lets the user attach files and photos with a normal file input. iOS shows
/// its own picker, and the host app must explain why it may touch the photo library and
/// camera, otherwise the app crashes when the user picks that option:
/// - `NSPhotoLibraryUsageDescription` when choosing a photo
/// - `NSCameraUsageDescription` when taking a photo
///
/// Add `NSMicrophoneUsageDescription` only if you also expect video recording.
public enum Alma {
    /// Default chat host.
    public static let defaultBaseURL = AlmaConfiguration.defaultBaseURL

    private static let lock = NSLock()
    private static var configuration: AlmaConfiguration?
    private static var user: AlmaUser?
    private static let identity = VisitorIdentity()

    /// Call once at app start.
    /// - Parameters:
    ///   - publicId: The widget's public id.
    ///   - appKey: The widget's app key (`alma_app_…`).
    ///   - baseURL: Chat host. Only change it for local development.
    public static func configure(publicId: String, appKey: String, baseURL: URL = Alma.defaultBaseURL) {
        lock.lock()
        configuration = AlmaConfiguration(publicId: publicId, appKey: appKey, baseURL: baseURL)
        lock.unlock()
        AlmaPreloader.discardFromAnyThread()
    }

    /// Starts loading the chat in the background so `open(from:)` shows it at once.
    /// Call after `configure` (and `setUser`, if you use it), for example at app start or
    /// when the screen that leads to support appears. Safe to call repeatedly.
    ///
    /// `open(from:)` uses the preloaded page when it is for the same configuration and
    /// user and was started less than 10 minutes ago; otherwise it loads fresh.
    /// `configure`, `setUser` and `clearUser` discard it, and so does a memory warning.
    /// It costs one page load and some memory, and nothing is shown.
    @MainActor
    public static func preload() {
        guard let client = currentClient else {
            log("Alma.preload called before Alma.configure")
            return
        }
        AlmaPreloader.shared.preload(client: client, theme: .system)
    }

    /// Optional contact details for the conversation. Call any time before `open`.
    /// Each value is trimmed and cut at 200 characters.
    public static func setUser(name: String? = nil, email: String? = nil, phone: String? = nil) {
        lock.lock()
        let previous = user?.headerValue
        user = AlmaUser(name: name, email: email, phone: phone)
        let changed = previous != user?.headerValue
        lock.unlock()
        // An unchanged user (including "still none") keeps the preloaded page.
        if changed { AlmaPreloader.discardFromAnyThread() }
    }

    /// Logout: forgets the user and the visitor id (the next chat starts as a new visitor).
    public static func clearUser() {
        lock.lock()
        user = nil
        lock.unlock()
        identity.reset()
        AlmaPreloader.discardFromAnyThread()
    }

    /// Presents the chat full screen from `presenter`.
    @MainActor
    public static func open(from presenter: UIViewController) {
        guard let client = currentClient else {
            log("Alma.open called before Alma.configure")
            return
        }
        var top = presenter
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        if top is AlmaChatViewController { return }
        let controller = AlmaChatViewController(client: client)
        controller.modalPresentationStyle = .fullScreen
        top.present(controller, animated: true)
    }

    // MARK: Internal

    /// The configured client, or `nil` before `configure`.
    static var currentClient: AlmaClient? {
        lock.lock()
        defer { lock.unlock() }
        guard let configuration else { return nil }
        return AlmaClient(configuration: configuration, identity: identity, user: {
            lock.lock()
            defer { lock.unlock() }
            return user
        })
    }

    static func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        print("[Alma] \(message())")
        #endif
    }
}
#endif
