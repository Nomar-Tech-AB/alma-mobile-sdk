import Foundation

/// A snapshot of configuration, visitor identity and user, taken when the chat opens.
final class AlmaClient {
    let builder: AlmaRequestBuilder
    private let identity: VisitorIdentity
    private let userProvider: () -> AlmaUser?

    init(
        configuration: AlmaConfiguration,
        identity: VisitorIdentity = VisitorIdentity(),
        user: @escaping () -> AlmaUser? = { nil }
    ) {
        self.builder = AlmaRequestBuilder(configuration: configuration)
        self.identity = identity
        self.userProvider = user
    }

    /// What a page loaded now would be built from. Equal keys mean an equal page.
    func preloadKey(theme: AlmaTheme = .system) -> AlmaPreloadKey {
        AlmaPreloadKey(
            configuration: builder.configuration, visitorId: identity.visitorId,
            userHeader: userProvider()?.headerValue, theme: theme
        )
    }

    /// A fresh request with headers. Always load this; never `reload()`.
    func makeRequest(theme: AlmaTheme = .system) -> URLRequest? {
        builder.request(visitorId: identity.visitorId, user: userProvider(), theme: theme)
    }
}
