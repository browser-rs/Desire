// E2E helper: wrap a DPP adapter JSON in a signed envelope.
// Usage: swift tests/tools/dpp-sign-adapter.swift <adapter.json> <signed.json> [base64 private key]
import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("usage: dpp-sign-adapter.swift <in.json> <out.json> [privateKeyBase64]\n".utf8))
    exit(2)
}
let input = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
let data = try Data(contentsOf: input)
guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let canonical = try? JSONSerialization.data(withJSONObject: payload,
                                                   options: [.sortedKeys]) else {
    exit(1)
}
let key: Curve25519.Signing.PrivateKey
if args.count >= 4, let raw = Data(base64Encoded: args[3]),
   let reused = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
    key = reused
} else {
    key = Curve25519.Signing.PrivateKey()
}
let hash = SHA256.hash(data: canonical)
let signature = try key.signature(for: Data(hash))
let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
let fingerprint = "sha256:" + SHA256.hash(data: key.publicKey.rawRepresentation)
    .map { String(format: "%02x", $0) }.joined()
let envelope: [String: Any] = [
    "payload": payload,
    "signature": signature.base64EncodedString(),
    "publicKey": publicKey,
    "keyFingerprint": fingerprint,
]
let out = try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys])
try out.write(to: output)
let meta = try JSONSerialization.data(withJSONObject: [
    "fingerprint": fingerprint, "publicKey": publicKey,
    "privateKey": key.rawRepresentation.base64EncodedString(),
], options: [.sortedKeys])
print(String(data: meta, encoding: .utf8)!)
