import Foundation

/// 技能契约只读桥（v0.9.36 A-06）：不返回技能正文，不写任何文件。
extension AutomationServer {
    static func skillContracts(_ query: [String: String]) -> [String: Any] {
        let reports: [SkillContractCore.Report]
        if let name = query["name"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            guard let skill = SkillStore.shared.skills.first(where: { $0.name == name }) else {
                return ["ok": false, "code": "skill-not-found", "error": "Error: skill not found"]
            }
            reports = [SkillContractService.report(for: skill)]
        } else {
            reports = SkillContractService.allReports()
        }
        return ["ok": true, "reports": reports.map(\.bridgeJSON),
                "generatedAt": Date().timeIntervalSince1970]
    }
}
