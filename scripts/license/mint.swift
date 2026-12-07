// Mints Collection keys: swift scripts/license/mint.swift [count]
// The signing key lives outside the repo, in ~/.local/share/chuxue/collection.key; the first run
// creates it and prints the public half to paste into Store.swift.
import CryptoKit
import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser
let keyURL = home.appendingPathComponent(".local/share/chuxue/collection.key")
let signer: Curve25519.Signing.PrivateKey
if FileManager.default.fileExists(atPath: keyURL.path) {
    // Never replace an existing key: every key sold so far was signed with it.
    signer = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyURL))
} else {
    signer = Curve25519.Signing.PrivateKey()
    try FileManager.default.createDirectory(at: keyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    // No data-protection class here: .completeFileProtection makes the file unreadable on macOS.
    try signer.rawRepresentation.write(to: keyURL, options: .withoutOverwriting)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
    FileHandle.standardError.write("new signing key; public half for Store.swift:\n\(signer.publicKey.rawRepresentation.base64EncodedString())\n".data(using: .utf8)!)
}

func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

let count = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 1 : 1
for _ in 0..<count {
    var serial = Data(count: 8)
    _ = serial.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 8, $0.baseAddress!) }
    let sig = try signer.signature(for: Data("chuxue/collection/".utf8) + serial)
    print("CX-" + b64url(serial + sig))
}
