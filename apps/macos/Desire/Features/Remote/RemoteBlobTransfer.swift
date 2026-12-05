import CryptoKit
import Foundation

/// **文件中转的线格式与纯逻辑**（v0.8.92 件 3，Foundation-only 进 tests/run.sh）：
/// 帧通道单帧 ≤32KB，任意文件走服务器 blob——内容与清单都用远程会话密钥端到端
/// 加密，服务器只见密文与大小。IO 与帧路由在 RemoteControlStore，这里不做 IO。
///
/// 线格式（iOS 端同此，改动即破坏两端兼容）：
/// - blob 体 = AES-256-GCM combined 的**原始字节**（nonce 12 ‖ 密文 ‖ tag 16）；
/// - `meta`（上传的查询参数、列表里回显）= 同一把密钥加密的清单 JSON，base64；
/// - 业务帧 `t = "file"`：`{id, name, mime, size, sha256}` 平铺在顶层，
///   与 `photo-*` 帧同一信道。
nonisolated enum RemoteBlobTransfer {

    /// 一份文件的清单。明文随业务帧走；它的密文是服务器上的 `meta`——
    /// 帧 24 小时就没了，离线更久的 Mac 只剩它可读（补投）。
    struct Manifest: Codable, Equatable {
        var name: String
        var mime: String
        /// 明文字节数
        var size: Int
        /// 明文的 SHA-256（十六进制小写）；空串 = 发送方没算，只比大小
        var sha256: String
    }

    /// 业务帧 `t = "file"`：告诉对端去取哪个 blob。
    struct FileFrame: Equatable {
        static let kind = "file"
        var id: String
        var manifest: Manifest

        init(id: String, manifest: Manifest) {
            self.id = id
            self.manifest = manifest
        }

        /// 发送侧用（`sendInner` 收字典）。
        var wire: [String: Any] {
            ["t": Self.kind, "id": id, "name": manifest.name, "mime": manifest.mime,
             "size": manifest.size, "sha256": manifest.sha256]
        }
    }

    enum Failure: Error, Equatable {
        case badKey
        case decryptFailed
        case empty
        /// 帧里声称的大小超出接收上限（带声称值）
        case tooLarge(Int)
        /// 大小或 SHA-256 与清单对不上
        case mismatch
    }

    /// 接收上限：对端是配对的手机，但清单是它说了算——声称超过这个数就不下。
    /// 与服务端的单文件上限（100MB 密文）不同口径：这里只防离谱的数。
    static let maxIncomingBytes = 256 * 1024 * 1024
    /// 单份明文的发送上限 = 服务端单文件上限减去 nonce + tag（28 字节）：
    /// 密文才是服务端量的对象。
    static let maxOutgoingBytes = 100 * 1024 * 1024 - 28

    private static let maxNameLength = 120

    /// 中转单帧硬顶（服务端 `MAX_PAYLOAD_BYTES`）：payload 是 E2E 密文的 base64 字符串。
    static let maxFramePayloadBytes = 32 * 1024

    /// 明文 JSON 加密后作为单帧 payload 的字符数（combined = 明文 + 28 字节，
    /// 再 base64：4 × ⌈n/3⌉）。发帧前用它判预算——超了就别发，静默丢帧最难查。
    static func encryptedPayloadLength(plaintextBytes: Int) -> Int {
        guard plaintextBytes >= 0 else { return 0 }
        let combined = plaintextBytes + 28
        return 4 * ((combined + 2) / 3)
    }

    /// 这帧发不发得出去。
    static func fitsFrameBudget(plaintextBytes: Int) -> Bool {
        encryptedPayloadLength(plaintextBytes: plaintextBytes) <= maxFramePayloadBytes
    }

    /// blob id 的形状（uuid simple）：路径参数只认它，别的形状不发请求。
    static func isBlobID(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // MARK: - 加解密（与 RemoteControlStore.encrypt / decrypt 同算法：AES-256-GCM，随机 nonce）

    static func seal(_ plaintext: Data, sessionKeyB64: String) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: try symmetricKey(sessionKeyB64))
        guard let combined = sealed.combined else { throw Failure.decryptFailed }
        return combined
    }

    /// 认证失败（密文被改 / 密钥不对）抛 `decryptFailed`。
    static func open(_ ciphertext: Data, sessionKeyB64: String) throws -> Data {
        let key = try symmetricKey(sessionKeyB64)
        do {
            return try AES.GCM.open(try AES.GCM.SealedBox(combined: ciphertext), using: key)
        } catch {
            throw Failure.decryptFailed
        }
    }

    private static func symmetricKey(_ sessionKeyB64: String) throws -> SymmetricKey {
        guard let data = Data(base64Encoded: sessionKeyB64), data.count == 32 else {
            throw Failure.badKey
        }
        return SymmetricKey(data: data)
    }

    /// 清单 → `meta`（base64，进 URL 查询参数）。
    static func encryptedManifest(_ manifest: Manifest, sessionKeyB64: String) -> String? {
        guard let json = try? SyncJSON.makeEncoder().encode(manifest),
              let sealed = try? seal(json, sessionKeyB64: sessionKeyB64) else { return nil }
        return sealed.base64EncodedString()
    }

    /// `meta` → 清单。nil = 不是这把密钥加密的。
    static func manifest(fromEncryptedMeta meta: String, sessionKeyB64: String) -> Manifest? {
        guard let sealed = Data(base64Encoded: meta),
              let plain = try? open(sealed, sessionKeyB64: sessionKeyB64),
              let manifest = try? SyncJSON.makeDecoder().decode(Manifest.self, from: plain) else {
            return nil
        }
        return manifest
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 下载前先看帧里声称的大小：离谱的数不值得下。
    static func claimedSizeFailure(_ manifest: Manifest) -> Failure? {
        manifest.size > maxIncomingBytes ? .tooLarge(manifest.size) : nil
    }

    /// 明文与清单核对；nil = 一致。GCM 已保证密文完整，这一步查的是
    /// **发送方**有没有把清单写错（文件与清单不是同一份）。大小按"声称了才比"
    /// （≤0 = 没声称），SHA-256 同理。
    static func verify(_ plaintext: Data, against manifest: Manifest) -> Failure? {
        if plaintext.isEmpty { return .empty }
        if plaintext.count > maxIncomingBytes { return .tooLarge(plaintext.count) }
        if manifest.size > 0 && plaintext.count != manifest.size { return .mismatch }
        if !manifest.sha256.isEmpty && sha256Hex(plaintext) != manifest.sha256.lowercased() {
            return .mismatch
        }
        return nil
    }

    // MARK: - 落盘名

    /// 落盘名：`<时间戳>-<清洗后的名>`；名不可用时按 MIME 给一个默认名。
    static func landingName(_ manifest: Manifest, stamp: String) -> String {
        "\(stamp)-\(sanitizedBaseName(manifest.name, mime: manifest.mime))"
    }

    /// 去路径成分、控制字符与反斜杠；`.` / 空名给默认名；过长保住扩展名。
    static func sanitizedBaseName(_ raw: String, mime: String) -> String {
        let base = (raw as NSString).lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_ "))
        var cleaned = base
            .components(separatedBy: allowed.inverted)
            .joined()
            .trimmingCharacters(in: .whitespaces)
        let usable = cleaned.contains { !$0.isWhitespace && $0 != "." }
        if !usable {
            return "file.\(fileExtension(forMIME: mime))"
        }
        if cleaned.count > maxNameLength {
            let ext = (cleaned as NSString).pathExtension
            let stem = String(((cleaned as NSString).deletingPathExtension).prefix(maxNameLength / 2))
            cleaned = ext.isEmpty ? stem : "\(stem).\(ext)"
        }
        return cleaned
    }

    /// 常见 MIME → 扩展名；不认识的给 `bin`。
    static func fileExtension(forMIME mime: String) -> String {
        let lowered = mime.lowercased()
        let table: [(suffix: String, ext: String)] = [
            ("pdf", "pdf"), ("png", "png"), ("jpeg", "jpg"), ("jpg", "jpg"), ("gif", "gif"),
            ("webp", "webp"), ("heic", "heic"), ("mp4", "mp4"), ("quicktime", "mov"),
            ("mpeg", "mp3"), ("aac", "aac"), ("wav", "wav"), ("plain", "txt"), ("markdown", "md"),
            ("json", "json"), ("csv", "csv"), ("zip", "zip"), ("html", "html"),
            ("wordprocessingml.document", "docx"), ("spreadsheetml.sheet", "xlsx"),
            ("presentationml.presentation", "pptx"), ("presentationml.slideshow", "pptx"),
            ("msword", "doc"), ("ms-excel", "xls"), ("ms-powerpoint", "ppt"),
        ]
        return table.first { lowered.hasSuffix($0.suffix) }?.ext ?? "bin"
    }
}
