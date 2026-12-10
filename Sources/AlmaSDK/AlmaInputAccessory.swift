#if canImport(UIKit) && canImport(WebKit)
import ObjectiveC
import UIKit
import WebKit

/// Removes the form accessory bar (up / down / done) that WKWebView shows above the
/// keyboard. The page has its own input field and the bar only eats height.
///
/// WKWebView has no public switch for it. The well-known technique: the web view's
/// scroll view hosts a private content view (`WKContentView`) that answers
/// `inputAccessoryView`. We give that one view a runtime-created subclass that answers
/// `nil`. Everything is guarded: if the private class is not found or any runtime call
/// fails, nothing changes and the bar simply stays.
enum AlmaInputAccessory {
    private static let subclassPrefix = "AlmaNoAccessory_"

    /// Returns `true` when the bar was removed (or already is).
    @discardableResult
    static func removeBar(from webView: WKWebView) -> Bool {
        guard let content = webView.scrollView.subviews.first(where: {
            let name = NSStringFromClass(type(of: $0))
            return name.hasPrefix("WKContent") || name.hasPrefix(subclassPrefix)
        }) else { return false }

        let original: AnyClass = type(of: content)
        let originalName = NSStringFromClass(original)
        if originalName.hasPrefix(subclassPrefix) { return true }

        let name = subclassPrefix + originalName
        if let existing = NSClassFromString(name) {
            object_setClass(content, existing)
            return true
        }
        guard let subclass = objc_allocateClassPair(original, name, 0) else { return false }
        let block: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
        let implementation = imp_implementationWithBlock(block)
        guard class_addMethod(subclass, NSSelectorFromString("inputAccessoryView"), implementation, "@@:") else {
            imp_removeBlock(implementation)
            objc_disposeClassPair(subclass)
            return false
        }
        objc_registerClassPair(subclass)
        object_setClass(content, subclass)
        return true
    }
}
#endif
