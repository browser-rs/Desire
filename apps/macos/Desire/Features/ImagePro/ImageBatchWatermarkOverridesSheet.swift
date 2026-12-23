import SwiftUI

/// 批量水印逐图参数覆盖 Sheet（v0.9.51 I-22）：查看每项有效参数来源，
/// 对未完成项设置/清除覆盖；运行中的作业只读。
struct ImageBatchWatermarkOverridesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var jobs = JobStore.shared
    @State private var selectedJobID: UUID?
    @State private var manifest: ImageBatchWatermarkManifestCore.Manifest?
    @State private var errorText: String?
    @State private var editingItemID: UUID?
    @State private var editKind: ImageWatermarkParams.Kind = .text
    @State private var editText = ""
    @State private var editImagePath = ""
    @State private var editOpacity = 0.6
    @State private var editScale = 0.04
    @State private var editPosition = 8
    @State private var editTile = false

    private var batchJobs: [JobRecord] {
        jobs.jobs.filter { $0.source == "image-batch-watermark" }
    }

    private var activeJob: JobRecord? {
        batchJobs.first { $0.id == selectedJobID }
    }

    private var isJobActive: Bool {
        activeJob?.state.isActive == true
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "slider.horizontal.3",
            title: String(localized: "Per-image Overrides"),
            subtitle: String(localized: "Give individual images their own watermark; other images keep following the batch defaults."),
            width: 700,
            height: 620,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if batchJobs.isEmpty {
                        Text(String(localized: "No batch watermark jobs yet."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                    } else {
                        HStack(spacing: 8) {
                            Picker("", selection: $selectedJobID) {
                                ForEach(batchJobs) { job in
                                    Text(job.title).tag(Optional(job.id))
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(maxWidth: 320)
                            .accessibilityIdentifier("image.batchWatermark.overrides.jobPicker")
                            Spacer()
                            Button(String(localized: "Clear All Overrides")) { clearAll() }
                                .controlSize(.small)
                                .disabled(isJobActive || manifest == nil)
                                .accessibilityIdentifier("image.batchWatermark.overrides.clearAll")
                        }
                        if let errorText {
                            Text(errorText)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("image.batchWatermark.overrides.error")
                        }
                        if isJobActive {
                            Text(String(localized: "The batch is still running — editing overrides is available after it finishes."))
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }
                        if let manifest {
                            Text(String(format: String(localized: "%lld items · defaults: %@"), Int64(manifest.items.count), baseSummary(manifest.operation)))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(manifest.items.enumerated()), id: \.element.id) { index, item in
                                        itemRow(item, index: index)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 4)
                .onAppear {
                    if selectedJobID == nil { selectedJobID = batchJobs.first?.id }
                    reload()
                }
                .onChange(of: selectedJobID) { _, _ in
                    editingItemID = nil
                    errorText = nil
                    reload()
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("image.batchWatermark.overrides.sheet")
    }

    private func baseSummary(_ params: ImageWatermarkParams) -> String {
        let content = params.kind == .text ? params.text : (params.imagePath as NSString).lastPathComponent
        return "\(content) · \(Int((params.opacity * 100).rounded()))% · \(String(format: "%.2f", params.scale))"
    }

    private func summary(_ params: ImageWatermarkParams) -> String {
        baseSummary(params)
    }

    private func reload() {
        let id = selectedJobID ?? batchJobs.first?.id
        if selectedJobID == nil { selectedJobID = id }
        guard let id else { manifest = nil; return }
        switch ImageBatchWatermarkStore.shared.manifestView(jobID: id) {
        case .success(let view):
            manifest = view.manifest
        case .failure(let failure):
            manifest = nil
            errorText = failure.code
        }
    }

    private func stateLabel(_ state: ImageBatchWatermarkManifestCore.ItemState) -> String {
        switch state {
        case .pending: return String(localized: "Pending")
        case .done: return String(localized: "Done")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        }
    }

    @ViewBuilder
    private func itemRow(_ item: ImageBatchWatermarkManifestCore.Item, index: Int) -> some View {
        let editable = !isJobActive && item.state != .done
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: item.state == .done ? "checkmark.circle.fill" : (item.state == .failed ? "xmark.circle.fill" : "circle"))
                    .font(.system(size: 11))
                    .foregroundStyle(item.state == .done ? .green : (item.state == .failed ? .red : .secondary))
                Text((item.sourceRelativePath as NSString).lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(stateLabel(item.state))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                if item.override != nil {
                    Text(String(localized: "Custom"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(appAccent)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(appAccent.opacity(0.14)))
                }
                Spacer()
                Button(String(localized: "Edit…")) { beginEdit(item, in: manifest) }
                    .controlSize(.small)
                    .disabled(!editable)
                    .accessibilityIdentifier("image.batchWatermark.overrides.edit.\(index)")
                Button(String(localized: "Reset")) {
                    reset(item)
                }
                .controlSize(.small)
                .disabled(!editable || item.override == nil)
                .accessibilityIdentifier("image.batchWatermark.overrides.reset.\(index)")
            }
            let effective = item.override ?? manifest?.operation
            if let effective {
                Text(summary(effective))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            if editingItemID == item.id {
                editForm
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("image.batchWatermark.overrides.row.\(index)")
    }

    private var editForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: $editKind) {
                Text(String(localized: "Text")).tag(ImageWatermarkParams.Kind.text)
                Text(String(localized: "Image")).tag(ImageWatermarkParams.Kind.image)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            if editKind == .text {
                TextField(String(localized: "Watermark text"), text: $editText)
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField(String(localized: "Watermark image path"), text: $editImagePath)
                    .textFieldStyle(.roundedBorder)
            }
            HStack(spacing: 8) {
                Text(String(localized: "Opacity")).font(.caption)
                Slider(value: $editOpacity, in: 0.05...1)
                Text("\(Int((editOpacity * 100).rounded()))%").font(.system(size: 10, design: .monospaced)).frame(width: 34)
            }
            HStack(spacing: 8) {
                Text(String(localized: "Scale")).font(.caption)
                Slider(value: $editScale, in: 0.02...0.15)
                Text(String(format: "%.2f", editScale)).font(.system(size: 10, design: .monospaced)).frame(width: 34)
            }
            HStack(spacing: 8) {
                Picker(String(localized: "Position"), selection: $editPosition) {
                    ForEach(0..<9, id: \.self) { p in
                        Text("\(p)").tag(p)
                    }
                }
                .frame(width: 130)
                Toggle(String(localized: "Tile"), isOn: $editTile)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(String(localized: "Cancel")) { editingItemID = nil }
                    .controlSize(.small)
                Button(String(localized: "Save")) { saveEdit() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("image.batchWatermark.overrides.saveEdit")
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }

    private func beginEdit(_ item: ImageBatchWatermarkManifestCore.Item,
                           in manifest: ImageBatchWatermarkManifestCore.Manifest?) {
        guard let manifest else { return }
        let effective = item.override ?? manifest.operation
        editingItemID = item.id
        editKind = effective.kind
        editText = effective.text
        editImagePath = effective.imagePath
        editOpacity = effective.opacity
        editScale = effective.scale
        editPosition = effective.position
        editTile = effective.tile
    }

    private func saveEdit() {
        guard let jobID = selectedJobID, let itemID = editingItemID, let manifest else { return }
        var params = manifest.items.first(where: { $0.id == itemID })?.override ?? manifest.operation
        params.kind = editKind
        params.text = editText
        params.imagePath = editImagePath
        params.opacity = editOpacity
        params.scale = editScale
        params.position = editPosition
        params.tile = editTile
        switch ImageBatchWatermarkStore.shared.setOverride(jobID: jobID, itemID: itemID, params: params) {
        case .success:
            editingItemID = nil
            errorText = nil
            reload()
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func reset(_ item: ImageBatchWatermarkManifestCore.Item) {
        guard let jobID = selectedJobID else { return }
        switch ImageBatchWatermarkStore.shared.clearOverride(jobID: jobID, itemID: item.id) {
        case .success:
            errorText = nil
            if editingItemID == item.id { editingItemID = nil }
            reload()
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func clearAll() {
        guard let jobID = selectedJobID else { return }
        switch ImageBatchWatermarkStore.shared.clearAllOverrides(jobID: jobID) {
        case .success:
            errorText = nil
            editingItemID = nil
            reload()
        case .failure(let failure):
            errorText = failure.code
        }
    }

    @Environment(\.appAccent) private var appAccent: Color
}
