#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit

/// The Alma chat as a SwiftUI view. Use it full screen, for example in a `fullScreenCover`,
/// or use the `.almaChat(isPresented:)` modifier. `onClose` runs when the chat page's close
/// button is tapped; by default the view dismisses itself through the environment.
public struct AlmaChatView: UIViewControllerRepresentable {
    private let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    public func makeUIViewController(context: Context) -> UIViewController {
        let controller = AlmaChatViewController(client: Alma.currentClient)
        controller.onClose = { [onClose, dismiss] in
            if let onClose { onClose() } else { dismiss() }
        }
        return controller
    }

    public func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

public extension View {
    /// Presents the Alma chat full screen while `isPresented` is true.
    func almaChat(isPresented: Binding<Bool>) -> some View {
        fullScreenCover(isPresented: isPresented) {
            AlmaChatView(onClose: { isPresented.wrappedValue = false })
                .ignoresSafeArea()
        }
    }
}
#endif
