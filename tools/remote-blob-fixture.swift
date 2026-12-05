// 手机侧替身（v0.8.92 件 3 的 E2E 用）：独立实现远程文件中转的线格式，
// **不引用 app 的任何代码**——Mac 端能与它互通，才算证明线格式两头一致。
//
//   remote-blob-fixture seal <key-b64> <in> <out>      明文 → AES-256-GCM combined（原始字节）
//   remote-blob-fixture open <key-b64> <in>            combined（原始字节）→ 明文，写 stdout
//   remote-blob-fixture meta <key-b64> <name> <mime> <size> <sha256hex>
//                                                     清单 JSON 加密 → base64（上传的 meta）
//   remote-blob-fixture seal-frame <key-b64> <json>    内层帧 JSON 加密 → base64（/remote/push 的 payload）
//   remote-blob-fixture open-frame <key-b64> <b64>     payload → 明文 JSON，写 stdout
//   remote-blob-fixture sha <in>                       明文的 SHA-256（十六进制小写）
//
// 线格式：密钥 = 会话密钥原文 32 字节；随机 nonce 12 字节；
// combined = nonce ‖ 密文 ‖ tag(16)。与 apps/macos/Desire/Features/Remote/RemoteBlobTransfer.swift
// 和 iOS 端相同，但这里刻意各写各的。
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func key(_ b64: String) -> SymmetricKey {
    guard let data = Data(base64Encoded: b64), data.count == 32 else { fail("bad key") }
    return SymmetricKey(data: data)
}

func read(_ path: String) -> Data {
    if path == "-" { return FileHandle.standardInput.readDataToEndOfFile() }
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { fail("cannot read \(path)") }
    return data
}

func write(_ path: String, _ data: Data) {
    if path == "-" {
        FileHandle.standardOutput.write(data)
    } else {
        do { try data.write(to: URL(fileURLWithPath: path)) } catch { fail("cannot write \(path)") }
    }
}

func openCombined(_ combined: Data, using key: SymmetricKey) -> Data {
    do {
        return try AES.GCM.open(try AES.GCM.SealedBox(combined: combined), using: key)
    } catch {
        fail("decrypt failed")
    }
}

func sealCombined(_ plain: Data, using key: SymmetricKey) -> Data {
    guard let combined = try? AES.GCM.seal(plain, using: key).combined else { fail("seal failed") }
    return combined
}

// 清单的 JSON 键序固定，与 Mac 端解码无关（只看键名）。
func manifestJSON(name: String, mime: String, size: Int, sha256: String) -> Data {
    let object: [String: Any] = ["name": name, "mime": mime, "size": size, "sha256": sha256]
    guard let data = try? JSONSerialization.data(withJSONObject: object) else { fail("json failed") }
    return data
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { fail("usage: seal|open|meta|seal-frame|open-frame|sha …") }
switch arguments[1] {
case "seal":
    guard arguments.count == 5 else { fail("seal <key-b64> <in> <out>") }
    write(arguments[4], sealCombined(read(arguments[3]), using: key(arguments[2])))
case "open":
    guard arguments.count == 4 else { fail("open <key-b64> <in>") }
    write("-", openCombined(read(arguments[3]), using: key(arguments[2])))
case "meta":
    guard arguments.count == 7, let size = Int(arguments[5]) else { fail("meta <key-b64> <name> <mime> <size> <sha256hex>") }
    let sealed = sealCombined(
        manifestJSON(name: arguments[3], mime: arguments[4], size: size, sha256: arguments[6]),
        using: key(arguments[2]))
    write("-", Data(sealed.base64EncodedString().utf8))
case "seal-frame":
    guard arguments.count == 4 else { fail("seal-frame <key-b64> <json>") }
    let sealed = sealCombined(Data(arguments[3].utf8), using: key(arguments[2]))
    write("-", Data(sealed.base64EncodedString().utf8))
case "open-frame":
    guard arguments.count == 4, let combined = Data(base64Encoded: arguments[3]) else { fail("open-frame <key-b64> <b64>") }
    write("-", openCombined(combined, using: key(arguments[2])))
case "sha":
    guard arguments.count == 3 else { fail("sha <in>") }
    write("-", Data(SHA256.hash(data: read(arguments[2])).map { String(format: "%02x", $0) }.joined().utf8))
default:
    fail("unknown command \(arguments[1])")
}
