import SwiftUI

/// 离屏任务行上的档案徽标（v0.9.3 件 3-1）。只在创建时捕获了档案的行上出现；
/// 档案已被删除时用橙色提示"回落 Default"——账号安全相关，不能静默。
struct OffscreenProfileBadge: View {
    let profileID: UUID?
    let containerID: UUID?

    var body: some View {
        if let profileID {
            let name = OffscreenProfileContext.profileName(profileID)
            let missing = name == nil
            Text(missing ? String(localized: "Profile deleted · Default")
                         : String(localized: "Profile: \(name ?? "")"))
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(missing ? Color.orange : Color.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill((missing ? Color.orange : Color.secondary).opacity(0.12)))
                .help(missing
                      ? String(localized: "The profile this task was created under was deleted — off-screen runs fall back to Default")
                      : String(localized: "Off-screen runs use this profile's login state"))
        }
    }
}
