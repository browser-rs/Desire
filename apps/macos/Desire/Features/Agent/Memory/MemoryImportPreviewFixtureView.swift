import AppKit
import Foundation
import SwiftUI

/// 离屏快照夹具（v0.9.45 A-16，`memoryimportpreview`）：固定导入预览数据
/// 在 `init` 备好，不访问 Store、偏好、文件或网络。
struct MemoryImportPreviewFixtureView: View {
    private let plan: MemoryImportPlanCore.Plan
    private let selectedIndices: Set<Int>

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let existingA = UUID(uuidString: "00000000-0000-4000-8000-000000000201") ?? UUID()
        let existingB = UUID(uuidString: "00000000-0000-4000-8000-000000000202") ?? UUID()
        let relatedA = UUID(uuidString: "00000000-0000-4000-8000-000000000203") ?? UUID()
        let relatedB = UUID(uuidString: "00000000-0000-4000-8000-000000000204") ?? UUID()

        let rows: [MemoryImportPlanCore.Row] = [
            .init(index: 0, content: "Prefers concise answers with a short summary first",
                  category: "preference", scopeRaw: "global", normalizedScope: "global",
                  source: nil, pinned: false, classification: .new, relatedCount: 0),
            .init(index: 1, content: "Release checklist needs staging verification before production deploy",
                  category: "fact", scopeRaw: "docs.example.com", normalizedScope: "docs.example.com",
                  source: "Release notes", pinned: true, classification: .new, relatedCount: 0),
            .init(index: 2, content: "Writes weekly planning notes on Monday morning",
                  category: "habit", scopeRaw: "global", normalizedScope: "global",
                  source: nil, pinned: false, classification: .new, relatedCount: 0),
            .init(index: 3, content: "Use the repository's existing date formatter instead of DateFormatter()",
                  category: "correction", scopeRaw: "github.com", normalizedScope: "github.com",
                  source: "Code review", pinned: true, classification: .new, relatedCount: 0),
            .init(index: 4, content: "Prefers concise replies",
                  category: "preference", scopeRaw: "global", normalizedScope: "global",
                  source: nil, pinned: false,
                  classification: .duplicate(kind: .exact, existingID: existingA),
                  relatedCount: 1),
            .init(index: 5, content: "Writes weekly planning notes Monday mornings",
                  category: "habit", scopeRaw: "global", normalizedScope: "global",
                  source: nil, pinned: false,
                  classification: .duplicate(kind: .near, existingID: existingB),
                  relatedCount: 1),
            .init(index: 6, content: "Deploy rollback plan uses canary metrics and owner signoff",
                  category: "fact", scopeRaw: "global", normalizedScope: "global",
                  source: nil, pinned: false,
                  classification: .needsReview(relatedIDs: [relatedA, relatedB]),
                  relatedCount: 2),
            .init(index: 7, content: "Imported from legacy export with broken scope",
                  category: "fact", scopeRaw: "bad host/path", normalizedScope: nil,
                  source: nil, pinned: false,
                  classification: .invalidScope(raw: "bad host/path"),
                  relatedCount: 0),
        ]

        let counts = MemoryImportPlanCore.Counts(
            new: 4, duplicate: 2, needsReview: 1, invalidScope: 1, pinnedNew: 2)
        let capacity = MemoryImportPlanCore.Capacity(
            limit: MemoryImportPlanCore.capacityLimit,
            current: 198, available: 2, selectedNewDefault: 4, overflow: 2)
        let fingerprint = MemoryImportPlanCore.sha256Hex(Data("memory-import-fixture".utf8))
        let planID = UUID(uuidString: "00000000-0000-4000-8000-000000000299") ?? UUID()
        plan = MemoryImportPlanCore.Plan(
            planID: planID,
            createdAt: now,
            expiresAt: now.addingTimeInterval(MemoryImportPlanCore.planTTL),
            profileID: nil,
            planHash: MemoryImportPlanCore.planHash(
                profileID: nil, existingFingerprint: fingerprint, rows: rows),
            existingFingerprint: fingerprint,
            rows: rows,
            counts: counts,
            capacity: capacity,
            warnings: ["duplicates-skipped", "needs-review-skipped",
                       "invalid-scope-skipped", "capacity-overflow"],
            truncated: false,
            parsedCount: rows.count,
            sourceName: "memory-backup.md",
            sourceBytes: 18_432)
        selectedIndices = Set(rows.filter { $0.classification.isNew }.map(\.index))
    }

    private var selectionOverflow: Int {
        max(0, selectedIndices.count - plan.capacity.available)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Import Memory Knowledge Base"))
                        .font(.headline)
                    Text(String(localized: "Preview first. Only clean new memories are imported; existing memories are never replaced or evicted."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .accessibilityIdentifier("memory.import.close")
            }
            HStack(spacing: 6) {
                Text(plan.sourceName ?? String(localized: "Pasted Markdown"))
                    .font(.system(size: 11, weight: .medium))
                Text(ByteCountFormatter.string(fromByteCount: Int64(plan.sourceBytes),
                                               countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Parsed %lld"),
                            Int64(plan.parsedCount)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            HStack(spacing: 6) {
                countChip(String(localized: "New facts"), value: plan.counts.new, color: .green)
                countChip(String(localized: "Duplicates"), value: plan.counts.duplicate, color: .gray)
                countChip(String(localized: "Needs review"), value: plan.counts.needsReview, color: .orange)
                countChip(String(localized: "Invalid scope"), value: plan.counts.invalidScope, color: .red)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(String(format: String(localized: "Capacity %lld/%lld (%lld available)"),
                            Int64(plan.capacity.current),
                            Int64(plan.capacity.limit),
                            Int64(plan.capacity.available)))
                Text(String(format: String(localized: "%lld pinned new"),
                            Int64(plan.counts.pinnedNew)))
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if selectionOverflow > 0 {
                warningRow(String(format: String(localized: "Selected %lld exceeds the %lld available slot(s). Uncheck some rows."),
                                  Int64(selectedIndices.count),
                                  Int64(plan.capacity.available)))
            }
            HStack(spacing: 8) {
                Button(String(localized: "Select all new")) {}
                    .controlSize(.small)
                Button(String(localized: "Deselect all")) {}
                    .controlSize(.small)
                Spacer()
                Text(String(format: String(localized: "Selected %lld / %lld available"),
                            Int64(selectedIndices.count),
                            Int64(plan.capacity.available)))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(plan.rows, id: \.index) { row in
                        rowView(row)
                        Divider().opacity(0.4)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.4)))
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Cancel")) {}
                Button(String(format: String(localized: "Import %lld"),
                              Int64(selectedIndices.count))) {}
                    .buttonStyle(.borderedProminent)
                    .disabled(true)
                    .accessibilityIdentifier("memory.import.apply")
            }
        }
        .padding(16)
        .frame(width: 760, height: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("memory.import.preview")
    }

    private func rowView(_ row: MemoryImportPlanCore.Row) -> some View {
        let isNew = row.classification.isNew
        let isSelected = selectedIndices.contains(row.index)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: isNew
                  ? (isSelected ? "checkmark.circle.fill" : "circle")
                  : "minus.circle")
                .font(.system(size: 13))
                .foregroundStyle(isNew ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .opacity(isNew && !isSelected ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    badge(classificationLabel(row.classification),
                          color: badgeColor(row.classification))
                    if row.pinned {
                        Label(String(localized: "Pinned"), systemImage: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                    }
                    Text(verbatim: row.normalizedScope ?? row.scopeRaw)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let source = row.source {
                        Text(verbatim: source)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Text(row.contentPreview)
                    .font(.system(size: 11.5))
                    .lineLimit(2)
                if let note = rowNote(row) {
                    Text(note)
                        .font(.system(size: 9.5))
                        .foregroundStyle(row.classification.kind == "invalidScope" ? .red : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("memory.import.row.\(row.index)")
    }

    private func warningRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(text)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func countChip(_ title: String, value: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
            Text(verbatim: "\(value)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
        .foregroundStyle(color)
    }

    private func badge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundStyle(color)
    }

    private func classificationLabel(_ classification: MemoryImportPlanCore.Classification) -> String {
        switch classification {
        case .new:
            return String(localized: "New fact")
        case .duplicate(let kind, _):
            return kind == .exact
                ? String(localized: "Duplicate (exact)")
                : String(localized: "Near duplicate")
        case .needsReview:
            return String(localized: "Needs review")
        case .invalidScope:
            return String(localized: "Invalid scope")
        }
    }

    private func badgeColor(_ classification: MemoryImportPlanCore.Classification) -> Color {
        switch classification {
        case .new: return .green
        case .duplicate: return .gray
        case .needsReview: return .orange
        case .invalidScope: return .red
        }
    }

    private func rowNote(_ row: MemoryImportPlanCore.Row) -> String? {
        switch row.classification {
        case .new:
            return nil
        case .duplicate:
            return String(localized: "Skipped — already in memory.")
        case .needsReview:
            return String(format: String(localized: "Related to %lld existing memory(ies) — not imported. Review in the Conflict Wizard."),
                          Int64(row.relatedCount))
        case .invalidScope:
            return String(format: String(localized: "Invalid scope “%@” — not imported and never promoted to global."),
                          row.scopeRaw)
        }
    }
}
