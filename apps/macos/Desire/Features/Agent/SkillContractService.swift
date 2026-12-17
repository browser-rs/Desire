import Foundation

/// 技能契约体检服务（v0.9.36 A-06）：从 SkillStore 读取正文/附属文件/触发样本，
/// 生成只读报告；不写盘、不调用模型、不自动改技能。
@MainActor
enum SkillContractService {
    private static func knownToolNames() -> Set<String> {
        var names = Set(BrowserToolProvider.toolDefs.map(\.function.name))
        names.formUnion(MCPStore.shared.toolDefs.map(\.function.name))
        names.insert("useTools")
        return names
    }

    private static func triggerMap(_ skills: [SkillStore.Skill]) -> [String: Set<String>] {
        var map: [String: Set<String>] = [:]
        for skill in skills {
            guard let text = SkillStore.shared.body(for: skill.name),
                  let frontmatter = SkillVars.frontmatterBlock(text) else { continue }
            let handwritten = SkillVars.triggerPhrases(frontmatter: frontmatter)
            let learned = SkillStore.shared.usage[skill.name]?.triggers ?? []
            let samples = SkillTrigger.merge(learned: learned, handwritten: handwritten)
                .map { SkillTrigger.normalize($0.text) }
                .filter { !$0.isEmpty }
            map[skill.name] = Set(samples)
        }
        return map
    }

    static func report(for skill: SkillStore.Skill,
                       allSkills: [SkillStore.Skill]? = nil) -> SkillContractCore.Report {
        let skills = allSkills ?? SkillStore.shared.skills
        let text = SkillStore.shared.body(for: skill.name) ?? ""
        let frontmatter = SkillVars.frontmatterBlock(text)
        let body = SkillContractCore.stripFrontmatter(text)
        var declaredVars = skill.vars
        if declaredVars.isEmpty, let frontmatter {
            declaredVars = SkillVars.parse(frontmatter: frontmatter)
        }
        let declaredTools = skill.declaredTools ?? SkillVars.declaredTools(text)
        let companions = skill.directory.map {
            SkillStore.companionFiles(in: $0).map(\.relative)
        } ?? []
        var triggers: [String] = []
        if let frontmatter {
            let handwritten = SkillVars.triggerPhrases(frontmatter: frontmatter)
            let learned = SkillStore.shared.usage[skill.name]?.triggers ?? []
            triggers = SkillTrigger.merge(learned: learned, handwritten: handwritten)
                .map(\.text)
        }
        let triggerOwners = triggerMap(skills)
        let own = triggerOwners[skill.name] ?? []
        let conflicts = own.filter { phrase in
            skills.contains { other in
                other.name != skill.name && (triggerOwners[other.name]?.contains(phrase) ?? false)
            }
        }
        let input = SkillContractCore.Input(
            name: skill.name,
            description: skill.description,
            frontmatterPresent: frontmatter != nil,
            body: body,
            declaredVars: declaredVars,
            declaredTools: declaredTools,
            companionPaths: companions,
            knownTools: knownToolNames(),
            triggerPhrases: triggers,
            conflictingTriggers: Array(conflicts).sorted())
        return SkillContractCore.assess(input)
    }

    static func allReports() -> [SkillContractCore.Report] {
        let skills = SkillStore.shared.skills
        return skills.map { report(for: $0, allSkills: skills) }
            .sorted { $0.skill < $1.skill }
    }
}
