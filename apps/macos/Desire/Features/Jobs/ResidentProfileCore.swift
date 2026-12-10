import Foundation

/// 常驻作业的档案/容器解析（v0.9.14 ②-2，Foundation-only）。
///
/// 只决定“这次常驻运行落到哪个浏览器档案”；缺档案时回退 Default 并标记，
/// 由 UI/Jobs 行显示橙色徽标。真正的 data store/会话构造在 runner。
nonisolated enum ResidentProfileCore {
    struct Resolution: Equatable, Sendable {
        var profileID: UUID?
        var containerID: UUID?
        var isFallback: Bool
        var reason: String?
    }

    static func resolve(profileID: UUID?,
                        containerID: UUID?,
                        knownProfiles: Set<UUID>,
                        knownContainers: Set<UUID>) -> Resolution {
        if let profileID, !knownProfiles.contains(profileID) {
            return Resolution(profileID: nil, containerID: nil,
                              isFallback: true, reason: "profile missing")
        }
        if let containerID, !knownContainers.contains(containerID) {
            return Resolution(profileID: profileID, containerID: nil,
                              isFallback: true, reason: "container missing")
        }
        return Resolution(profileID: profileID, containerID: containerID,
                          isFallback: false, reason: nil)
    }

    /// 捕获时优先有效档案；没有档案才用容器；都没有 = Default。
    static func captured(profileID: UUID?, containerID: UUID?) -> Resolution {
        if let profileID {
            return Resolution(profileID: profileID, containerID: nil,
                              isFallback: false, reason: nil)
        }
        if let containerID {
            return Resolution(profileID: nil, containerID: containerID,
                              isFallback: false, reason: nil)
        }
        return Resolution(profileID: nil, containerID: nil,
                          isFallback: false, reason: nil)
    }
}
