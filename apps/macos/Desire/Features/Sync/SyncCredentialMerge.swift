import Foundation

/// 凭据域（密码 / 支付卡，v0.8.92 件 1）的同步载荷、身份与合并。纯逻辑（harness
/// 里没有默认隔离，全部按非隔离编译），tests/run.sh 覆盖；**这里不碰钥匙串**——秘密只在载荷里，载荷只存在于密文内部。
///
/// 两域都是记录级 LWW + 墓碑，合并核心复用 FlatSyncMerge（远端旧 → 忽略；
/// 同刻非删除 → 忽略；同刻删除 → 应用；远端新 → 盖写）。不做冲突卡：输掉的
/// 一方直接被覆盖，胜负只看修改时间。
nonisolated struct PasswordSyncPayload: Codable, Equatable {
    var domain: String
    var username: String
    var password: String
}

/// 本机一条密码的同步视图（内存态）。`password` 为空 = 秘密还没读进内存：
/// 照常参与裁决（修改戳有效），但不上送。
nonisolated struct PasswordSyncRecord: Equatable {
    var domain: String
    var username: String
    var password: String
    var updatedAt: Date
}

nonisolated enum PasswordSyncCore {
    /// 同步身份 = 钥匙串的身份（服务 + 账号）。`PasswordEntry.id` 每次启动都
    /// 重新生成（钥匙串条目没有 UUID），不能当跨设备的身份。域名带长度前缀，
    /// 让 (域名, 用户名) 到字符串的映射是单射——两边都可能含 `|`。
    static func identity(domain: String, username: String) -> String {
        "\(domain.utf8.count):\(domain)\(username)"
    }
}

/// 支付卡载荷：卡号随记录走、只在密文内。CVV 应用里根本没有字段，从不传输。
nonisolated struct PaymentCardSyncPayload: Codable, Equatable {
    var id: UUID
    var label: String
    var cardholder: String
    /// 数字串（无分隔符）。
    var number: String
    var expiryMonth: Int
    var expiryYear: Int
    var createdAt: Date
}

/// 本机一张卡的同步视图：元数据 + 已读进内存的卡号（空 = 还没读到）。
nonisolated struct PaymentCardSyncRecord: Equatable {
    var card: PaymentCard
    var number: String
}

/// 合并入口保持默认的主线程隔离：它调用的 `FlatSyncMerge` 与线路类型在应用里
/// 都是主线程隔离的。传给合并核心的闭包只能用非隔离的东西（身份计算、值类型构造）。
enum CredentialSync {

    /// 线路条目的 clientId 必须已经是真实身份（调用方解密后回填）。
    static func mergePasswords(
        base: [PasswordSyncRecord],
        remote: [SyncWireItem<PasswordSyncPayload>]
    ) -> [PasswordSyncRecord] {
        FlatSyncMerge.merge(
            base: base,
            remote: remote,
            idOf: { PasswordSyncCore.identity(domain: $0.domain, username: $0.username) },
            updatedAtOf: { $0.updatedAt },
            make: { _, payload, at in
                PasswordSyncRecord(domain: payload.domain, username: payload.username,
                                   password: payload.password, updatedAt: at)
            },
            update: { record, payload, at in
                record.password = payload.password
                record.updatedAt = at
            }
        )
    }

    /// 线路条目的 clientId 必须已经是卡片 UUID（调用方解密后回填）。
    static func mergeCards(
        base: [PaymentCardSyncRecord],
        remote: [SyncWireItem<PaymentCardSyncPayload>]
    ) -> [PaymentCardSyncRecord] {
        FlatSyncMerge.merge(
            base: base,
            remote: remote,
            idOf: { $0.card.id.uuidString },
            updatedAtOf: { $0.card.updatedAt },
            make: { _, payload, at in
                let digits = PaymentCardNumber.digits(payload.number)
                return PaymentCardSyncRecord(
                    card: PaymentCard(
                        id: payload.id, label: payload.label, cardholder: payload.cardholder,
                        brand: PaymentCardNumber.brand(digits), last4: PaymentCardNumber.last4(digits),
                        expiryMonth: payload.expiryMonth, expiryYear: payload.expiryYear,
                        createdAt: payload.createdAt, updatedAt: at),
                    number: digits)
            },
            update: { record, payload, at in
                let digits = PaymentCardNumber.digits(payload.number)
                record.card.label = payload.label
                record.card.cardholder = payload.cardholder
                record.card.brand = PaymentCardNumber.brand(digits)
                record.card.last4 = PaymentCardNumber.last4(digits)
                record.card.expiryMonth = payload.expiryMonth
                record.card.expiryYear = payload.expiryYear
                record.card.updatedAt = at
                record.number = digits
            }
        )
    }

    /// 线路上的墓碑（密文线路条目，没有载荷）只带 HMAC。把它认回本地真实身份并
    /// 换成明文类型 `P` 的墓碑条目，好与活条目拼在一起进合并函数：只在候选集
    /// （本地条目 + 待删清单）里正向算 HMAC——服务器不解读，本端必须持有候选集。
    /// 认不出的墓碑丢弃（本地没有这条，删除对本地是空操作）。
    static func resolvingTombstones<P: Codable>(
        _ tombstones: [SyncWireItem<SyncEncryptedPayload>], candidates: [String],
        hmacOf: (String) -> String?
    ) -> [SyncWireItem<P>] {
        var realIDByHMAC: [String: String] = [:]
        for candidate in Set(candidates) {
            if let hmac = hmacOf(candidate) { realIDByHMAC[hmac] = candidate }
        }
        return tombstones.compactMap { item in
            guard let realID = realIDByHMAC[item.clientId] else { return nil }
            return SyncWireItem<P>(clientId: realID, clientUpdatedAt: item.clientUpdatedAt,
                                   deleted: true, payload: nil, updatedAt: item.updatedAt)
        }
    }
}
