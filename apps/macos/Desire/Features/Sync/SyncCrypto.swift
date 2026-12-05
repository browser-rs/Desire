import CommonCrypto
import CryptoKit
import Foundation

/// E2E 加密核心。威胁模型:服务器数据库被拖库/管理员不可信——
/// 服务器只存「不透明 client_id(HMAC)+ AES-GCM 密文 + 时间戳元数据」,
/// 主密钥(256 位)只在客户端 Keychain,永不上传;新设备靠用户手动导入 base64。
///
/// 派生:每域独立密钥(HKDF-SHA256,info 域分离),载荷键与 client_id 键分开——
/// client_id 用 HMAC(确定性,服务器保唯一性/等值匹配,读不出真实 id)。
nonisolated enum SyncCrypto {

    enum CryptoError: LocalizedError {
        case invalidKeyFormat
        case authenticationFailed
        case cryptoFailure(String)

        var errorDescription: String? {
            switch self {
            case .invalidKeyFormat: String(localized: "Invalid sync key format")
            case .authenticationFailed: String(localized: "Sync key does not match this data")
            case .cryptoFailure(let message): String(localized: "Sync encryption failed: \(message)")
            }
        }
    }

    static let envelopeVersion = 1
    private static let fingerprintLength = 16 // hex 字符数(展示用)

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var s = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }

    // MARK: - 主密钥(base64 对外;32 字节)

    public static func generateMasterKey() -> String {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }
    }

    public static func isValidMasterKeyBase64(_ text: String) -> Bool {
        guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespaces)) else {
            return false
        }
        return data.count == 32
    }

    private static func masterKey(_ base64: String) throws -> SymmetricKey {
        guard let data = Data(base64Encoded: base64.trimmingCharacters(in: .whitespaces)),
              data.count == 32 else {
            throw CryptoError.invalidKeyFormat
        }
        return SymmetricKey(data: data)
    }

    /// 密钥指纹:hex(HMAC(主密钥, "fingerprint")) 前 16 位,设置页展示用。
    public static func fingerprint(masterKeyBase64: String) throws -> String {
        String(try keyCheckHex(masterKeyBase64: masterKeyBase64).prefix(fingerprintLength))
    }

    /// 服务端存储/校验用的全量 64 位 hex(与 fingerprint 同源)。
    public static func keyCheckHex(masterKeyBase64: String) throws -> String {
        let key = try masterKey(masterKeyBase64)
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: key,
            salt: Data("desire-sync".utf8),
            info: Data("fingerprint".utf8),
            outputByteCount: 32
        )
        let tag = HMAC<SHA256>.authenticationCode(for: Data("fingerprint".utf8), using: derived)
        return Data(tag).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 密码派生 KEK + DEK 包裹(E2E 密钥托管)

    static let kdfIterations = 600_000
    static let kdfAlgorithm = "pbkdf2-sha256"

    /// KEK = PBKDF2-HMAC-SHA256(密码, 盐, 60 万次, 32B)。阻塞 ~0.3-0.6s,
    /// 仅在登录/注册/改密时调用,禁止放进同步周期。
    /// `iterations` 可显式给（备份文件头会记录自己的迭代次数）。
    static func deriveKEK(password: String, saltBase64: String,
                          iterations: UInt32 = UInt32(kdfIterations)) throws -> SymmetricKey {
        guard let salt = Data(base64Encoded: saltBase64) else {
            throw CryptoError.invalidKeyFormat
        }
        var derived = Data(repeating: 0, count: 32)
        var passwordBytes = Array(password.utf8CString) // 含结尾 NUL,与 C API 约定一致
        let status = derived.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    &passwordBytes, passwordBytes.count - 1,
                    saltPtr.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    derivedPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    32
                )
            }
        }
        guard status == kCCSuccess else {
            throw CryptoError.cryptoFailure("PBKDF2 failed: \(status)")
        }
        return SymmetricKey(data: derived)
    }

    static func generateSalt() -> String {
        var bytes = Data(repeating: 0, count: 16)
        _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        return bytes.base64EncodedString()
    }

    /// 用密码派生的 KEK 包裹 DEK → JSON 信封文本(上传服务端托管)。
    static func wrapDEK(dekBase64: String, password: String, saltBase64: String) throws -> String {
        guard let dekRaw = Data(base64Encoded: dekBase64), dekRaw.count == 32 else {
            throw CryptoError.invalidKeyFormat
        }
        let kek = try deriveKEK(password: password, saltBase64: saltBase64)
        let sealed: AES.GCM.SealedBox
        do {
            sealed = try AES.GCM.seal(dekRaw, using: kek)
        } catch {
            throw CryptoError.cryptoFailure("DEK wrap: \(error.localizedDescription)")
        }
        guard let combined = sealed.combined else {
            throw CryptoError.cryptoFailure("AES-GCM seal returned no combined representation")
        }
        let blob = SyncWrappedDek(
            v: envelopeVersion, kdf: kdfAlgorithm,
            iter: kdfIterations, ct: base64URL(combined))
        let data = try JSONEncoder().encode(blob)
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func unwrapDEK(_ wrappedJSON: String, password: String, saltBase64: String) throws -> String {
        guard let data = wrappedJSON.data(using: .utf8),
              let blob = try? JSONDecoder().decode(SyncWrappedDek.self, from: data) else {
            throw CryptoError.invalidKeyFormat
        }
        let kek = try deriveKEK(password: password, saltBase64: saltBase64)
        guard let combined = base64URLDecode(blob.ct) else {
            throw CryptoError.invalidKeyFormat
        }
        let sealed: AES.GCM.SealedBox
        let dekData: Data
        do {
            sealed = try AES.GCM.SealedBox(combined: combined)
            dekData = try AES.GCM.open(sealed, using: kek)
        } catch {
            throw CryptoError.authenticationFailed
        }
        return dekData.base64EncodedString()
    }

    // MARK: - 域派生密钥

    /// R2-18：派生结果缓存——此前 collect 每**条**数据都重新 HKDF + base64
    /// 解码主密钥（2000 条书签 = 2000 次派生）。密钥进程内不变，按
    /// (master, domain, purpose) 缓存一次即可。
    private static let keyCacheLock = NSLock()
    private nonisolated(unsafe) static var keyCache: [String: SymmetricKey] = [:]

    private static func domainKey(
        _ masterKeyBase64: String, domain: SyncDomain, purpose: String
    ) throws -> SymmetricKey {
        let cacheKey = "\(masterKeyBase64)/\(domain.rawValue)/\(purpose)"
        keyCacheLock.lock()
        if let cached = keyCache[cacheKey] {
            keyCacheLock.unlock()
            return cached
        }
        keyCacheLock.unlock()
        let master = try masterKey(masterKeyBase64)
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: master,
            salt: Data("desire-sync".utf8),
            info: Data("desire-sync/v1/\(domain.rawValue)/\(purpose)".utf8),
            outputByteCount: 32
        )
        keyCacheLock.lock()
        keyCache[cacheKey] = key
        keyCacheLock.unlock()
        return key
    }

    // MARK: - 载荷加密(AES-256-GCM,combined = nonce+ct+tag)

    public static func encrypt<T: Encodable>(
        _ value: T, domain: SyncDomain, masterKeyBase64: String
    ) throws -> SyncEncryptedPayload {
        let key = try domainKey(masterKeyBase64, domain: domain, purpose: "payload")
        let plaintext: Data
        do {
            plaintext = try SyncJSON.makeEncoder().encode(value)
        } catch {
            throw CryptoError.cryptoFailure("payload encode: \(error.localizedDescription)")
        }
        let sealed: AES.GCM.SealedBox
        do {
            sealed = try AES.GCM.seal(plaintext, using: key)
        } catch {
            throw CryptoError.cryptoFailure("AES-GCM seal: \(error.localizedDescription)")
        }
        guard let combined = sealed.combined else {
            throw CryptoError.cryptoFailure("AES-GCM seal returned no combined representation")
        }
        return SyncEncryptedPayload(
            v: envelopeVersion,
            ct: base64URL(combined)
        )
    }

    public static func decrypt<T: Decodable>(
        _ envelope: SyncEncryptedPayload, domain: SyncDomain,
        masterKeyBase64: String, as type: T.Type
    ) throws -> T {
        let plaintext = try decryptRaw(envelope, domain: domain, masterKeyBase64: masterKeyBase64)
        return try SyncJSON.makeDecoder().decode(T.self, from: plaintext)
    }

    /// 解密到**明文字节**（不做类型解码）——给只想要可读摘要的调用方
    /// （v0.7.23 冲突明细的标签提取）用。
    public static func decryptRaw(
        _ envelope: SyncEncryptedPayload, domain: SyncDomain, masterKeyBase64: String
    ) throws -> Data {
        guard envelope.v == envelopeVersion else {
            throw CryptoError.cryptoFailure("unknown envelope version \(envelope.v)")
        }
        guard let combined = base64URLDecode(envelope.ct) else {
            throw CryptoError.invalidKeyFormat
        }
        let key = try domainKey(masterKeyBase64, domain: domain, purpose: "payload")
        do {
            let sealed = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(sealed, using: key)
        } catch {
            // 认证失败 = 密钥不对或密文被篡改
            throw CryptoError.authenticationFailed
        }
    }

    /// 原始字节的同步负载（v0.8.93 件 2：白板图片经 blob 中转）。与载荷同一把
    /// 域密钥派生方式、**purpose 不同**（"blob"），AES-GCM combined。
    public static func sealData(
        _ data: Data, domain: SyncDomain, masterKeyBase64: String
    ) throws -> Data {
        let key = try domainKey(masterKeyBase64, domain: domain, purpose: "blob")
        guard let combined = try? AES.GCM.seal(data, using: key).combined else {
            throw CryptoError.cryptoFailure("AES-GCM seal returned no combined representation")
        }
        return combined
    }

    public static func openData(
        _ combined: Data, domain: SyncDomain, masterKeyBase64: String
    ) throws -> Data {
        let key = try domainKey(masterKeyBase64, domain: domain, purpose: "blob")
        do {
            return try AES.GCM.open(try AES.GCM.SealedBox(combined: combined), using: key)
        } catch {
            throw CryptoError.authenticationFailed
        }
    }

    /// 内容寻址（图片去重与校验用）。
    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - client_id(确定性 HMAC;服务器保唯一性,读不出真实 id)

    public static func hmacClientID(
        _ realID: String, domain: SyncDomain, masterKeyBase64: String
    ) throws -> String {
        // P2：此前派生失败静默回退**随机密钥**——同一真实 id 每轮算出不同
        // client_id，tombstone 与反查表永不匹配 → 删除同步永久失效。fail-fast。
        let key = try domainKey(masterKeyBase64, domain: domain, purpose: "client-id")
        let tag = HMAC<SHA256>.authenticationCode(for: Data(realID.utf8), using: key)
        return base64URL(Data(tag))
    }
}
