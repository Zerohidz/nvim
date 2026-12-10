import Foundation
import Security

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 3, ["store", "read"].contains(args[1]),
      args[2].range(of: "^[A-Z0-9_]+$", options: .regularExpression) != nil else {
    fail("Usage: grip-keychain store|read ACCOUNT")
}

let item: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "dadbod-grip",
    kSecAttrAccount as String: args[2]
]

if args[1] == "store" {
    let secret = FileHandle.standardInput.readDataToEndOfFile()
    guard !secret.isEmpty else { fail("Empty Keychain input") }
    var attributes = item
    attributes[kSecValueData as String] = secret
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else { fail("Keychain write failed (\(status))") }
} else {
    var request = item
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    guard status == errSecSuccess, let secret = result as? Data, !secret.isEmpty else {
        fail("Keychain read failed (\(status))")
    }
    FileHandle.standardOutput.write(secret)
}
