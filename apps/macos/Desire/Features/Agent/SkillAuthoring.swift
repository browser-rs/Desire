import Foundation

/// 技能自沉淀（saveSkill 工具）的**纯逻辑半边**：把模型交来的字段渲染成
/// SKILL.md（frontmatter name/description 与 SkillStore.parse 同构）。
/// Foundation-only：进 tests/run.sh 回归。落盘与 reload 在工具执行侧。
nonisolated enum SkillAuthoring {
    /// `extraFrontmatter` 保留编辑既有技能时原文的其余声明（vars/tools/triggers…）。
    /// 不传 = 只生成 name/description（新建/模型自沉淀的旧行为）。
    static func markdown(name: String, description: String, instructions: String,
                         extraFrontmatter: [String] = []) -> String {
        var body = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        // 正文若自带 frontmatter，剥掉——权威 frontmatter 由这里重新生成，
        // 避免嵌套两段 "---" 让解析器认错。
        if body.hasPrefix("---"), let end = body.range(of: "\n---") {
            body = String(body[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var front = [
            "name: \(name.trimmingCharacters(in: .whitespacesAndNewlines))",
            "description: \(description.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "))",
        ]
        let extras = extraFrontmatter
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("name:") && !$0.hasPrefix("description:") }
        front += extras
        return """
        ---
        \(front.joined(separator: "\n"))
        ---
        \(body)
        """
    }
}
