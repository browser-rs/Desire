import SwiftUI

struct ColorLookPackRequest: Identifiable {
    let id = UUID()
    let preview: VideoColorLookPackService.Preview
}

/// Look 迁移包导入预览 Sheet（v0.9.48 V-20）：冲突策略 + 整批应用。
struct ColorLookPackSheet: View {
    @ObservedObject var store: VideoEditorStore
    let preview: VideoColorLookPackService.Preview
    let onApplied: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var policy: VideoColorLookPackCore.ConflictPolicy = .rename
    @State private var confirmReplace = false
    @State private var errorText: String?

    private var existingNames: [String] { (store.project.colorLooks ?? []).map(\.name) }

    private var plan: [VideoColorLookPackCore.PlanItem] {
        if case .success(let items) = VideoColorLookPackCore.makePlan(
            incoming: preview.looks.map(\.name), existing: existingNames, policy: policy) {
            return items
        }
        return []
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "camera.filters",
            title: String(localized: "Import Color Look Pack"),
            subtitle: preview.packURL.lastPathComponent,
            width: 560,
            height: 520,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(format: String(localized: "%lld look(s) · %lld LUT file(s)"),
                                Int64(preview.looks.count), Int64(preview.manifest.luts.count)))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker(String(localized: "Conflict Policy"), selection: $policy) {
                        Text(String(localized: "Rename")).tag(VideoColorLookPackCore.ConflictPolicy.rename)
                        Text(String(localized: "Skip")).tag(VideoColorLookPackCore.ConflictPolicy.skip)
                        Text(String(localized: "Replace")).tag(VideoColorLookPackCore.ConflictPolicy.replace)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if policy == .replace {
                        Toggle(String(localized: "Confirm replacing existing Looks"), isOn: $confirmReplace)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(plan, id: \.incomingIndex) { item in
                                HStack(spacing: 6) {
                                    Text(item.action.uppercased())
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(item.action == "skip"
                                                         ? AnyShapeStyle(.secondary)
                                                         : AnyShapeStyle(.tint))
                                        .frame(width: 56, alignment: .leading)
                                    Text(item.name).font(.system(size: 11.5))
                                    if item.action == "rename" {
                                        Text("→ \(item.finalName)")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.primary.opacity(0.04)))
                            }
                        }
                    }
                    if let errorText { DesireSheetNotice(kind: .error, message: errorText) }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Apply Import")) { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(policy == .replace && !confirmReplace)
                        .accessibilityIdentifier("video.colorlook.pack.apply")
                }
            }
        )
    }

    private func apply() {
        do {
            let count = try VideoColorLookPackService.apply(
                preview: preview, expectedPackHash: preview.manifest.packHash,
                policy: policy, confirmReplace: confirmReplace, store: store)
            onApplied(count)
            dismiss()
        } catch let error as VideoColorLookPackService.Failure {
            errorText = error.message
        } catch {
            errorText = error.localizedDescription
        }
    }
}
