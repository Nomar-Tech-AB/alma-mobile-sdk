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

    /// A fresh request with headers. Always load this; never `reload()`.
    func makeRequest(theme: AlmaTheme = .system) -> URLRequest? {
        builder.request(visitorId: identity.visitorId, user: userProvider(), theme: theme)
    }
}
