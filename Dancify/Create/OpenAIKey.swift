import Foundation
import Security

/// The user's own OpenAI key. It lives in the macOS Keychain, never in settings or files.
struct OpenAIKey: Sendable {
    static let shared = OpenAIKey(service: "Dancify OpenAI API Key")
    static let page = URL(string: "https://platform.openai.com/api-keys")!

    struct Failure: LocalizedError {
        var status: OSStatus
        var errorDescription: String? {
            "The key couldn’t be saved in your Keychain. \(SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status).")"
        }
    }

    let service: String

    private var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "OpenAI"] }

    func load() -> String? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Asks only whether there is one, which never brings up a Keychain prompt.
    var isSaved: Bool { SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess }

    func save(_ key: String) throws {
        let data = Data(key.utf8)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging([kSecValueData: data, kSecAttrLabel: service]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    /// What was pasted, without stray spaces or line breaks; nil when it can't be a key.
    static func tidy(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.hasPrefix("sk-") && key.count >= 20 && key.allSatisfy { $0.isASCII && !$0.isWhitespace } ? key : nil
    }
}
