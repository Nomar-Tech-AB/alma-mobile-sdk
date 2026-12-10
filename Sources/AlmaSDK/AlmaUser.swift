import Foundation

/// Optional contact details the host app passes along with the chat.
struct AlmaUser: Equatable {
    static let maxFieldLength = 200

    var name: String?
    var email: String?
    var phone: String?

    /// Trims, drops empty fields and caps each field at 200 UTF-16 units
    /// (the unit a JavaScript `.length` check on the server counts).
    var normalized: AlmaUser {
        AlmaUser(
            name: AlmaUser.clean(name),
            email: AlmaUser.clean(email),
            phone: AlmaUser.clean(phone)
        )
    }

    var isEmpty: Bool {
        let n = normalized
        return n.name == nil && n.email == nil && n.phone == nil
    }

    /// Value of the `X-Alma-User` header: base64url (no padding) of UTF-8 JSON.
    /// `nil` when there is nothing to send.
    var headerValue: String? {
        let n = normalized
        var object: [String: String] = [:]
        if let name = n.name { object["name"] = name }
        if let email = n.email { object["email"] = email }
        if let phone = n.phone { object["phone"] = phone }
        guard !object.isEmpty else { return nil }
        guard let data = try? JSONSerialization.data(
            withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]
        ) else { return nil }
        return Base64URL.encode(data)
    }

    private static func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        var result = ""
        var units = 0
        for character in value {
            let count = String(character).utf16.count
            if units + count > maxFieldLength { break }
            result.append(character)
            units += count
        }
        return result
    }
}
