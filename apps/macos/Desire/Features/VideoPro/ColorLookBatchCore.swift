import Foundation

/// 颜色 Look 批量套用纯逻辑（v0.9.49 V-21，Foundation-only 进 harness）。
/// 只对视频轨片段应用；整批原子计算，任一目标不存在则整批失败零写。
nonisolated enum ColorLookBatchCore {
    enum Failure: Error, Equatable, Sendable {
        case lookNotFound
        case clipNotFound(UUID)
        case noTargets
        case noEligibleTargets

        var code: String {
            switch self {
            case .lookNotFound: return "look-not-found"
            case .clipNotFound: return "clip-not-found"
            case .noTargets: return "no-targets"
            case .noEligibleTargets: return "no-eligible-targets"
            }
        }
    }

    struct Outcome: Equatable, Sendable {
        var project: TimelineCore.Project
        var appliedIDs: [UUID]
        var unchangedIDs: [UUID]
        var skippedNonVisualIDs: [UUID]
        var changed: Int { appliedIDs.count }
    }

    static func apply(project: TimelineCore.Project, lookID: UUID,
                      targetIDs: [UUID]) -> Result<Outcome, Failure> {
        guard let looks = TimelineCore.ColorLookCore.sanitized(project.colorLooks),
              let look = looks.first(where: { $0.id == lookID }) else {
            return .failure(.lookNotFound)
        }
        return apply(project: project, grade: look.grade, targetIDs: targetIDs)
    }

    /// v0.9.50 V-22：直接按一套 grade 批量应用（全局库 Look 不先写入工程）。
    static func apply(project: TimelineCore.Project, grade: TimelineCore.ColorGrade,
                      targetIDs: [UUID]) -> Result<Outcome, Failure> {
        var seen = Set<UUID>()
        let ordered: [UUID] = targetIDs.filter { seen.insert($0).inserted }
        guard !ordered.isEmpty else { return .failure(.noTargets) }
        var eligible: [(id: UUID, clip: TimelineCore.Clip)] = []
        var skipped: [UUID] = []
        for id in ordered {
            guard let (track, clip) = TimelineCore.clip(project, withID: id) else {
                return .failure(.clipNotFound(id))
            }
            if track.kind == .video {
                eligible.append((id, clip))
            } else {
                skipped.append(id)
            }
        }
        guard !eligible.isEmpty else { return .failure(.noEligibleTargets) }
        let targetGrade = TimelineCore.ColorGrade.normalize(grade)
        var updated = project
        var applied: [UUID] = []
        var unchanged: [UUID] = []
        for item in eligible {
            let current = TimelineCore.ColorGrade.normalize(item.clip.colorGrade)
            if current == targetGrade {
                unchanged.append(item.id)
                continue
            }
            guard let next = TimelineCore.setColorGrade(updated, clipID: item.id, grade: grade) else {
                return .failure(.clipNotFound(item.id))
            }
            updated = next
            applied.append(item.id)
        }
        return .success(Outcome(project: updated, appliedIDs: applied,
                                unchangedIDs: unchanged, skippedNonVisualIDs: skipped))
    }
}
