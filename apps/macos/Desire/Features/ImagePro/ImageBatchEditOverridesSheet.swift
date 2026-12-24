import SwiftUI

/// 批量修图逐图参数覆盖 Sheet（v0.9.52 I-23）：查看每项有效参数来源，
/// 对未完成项设置/清除覆盖，或修改批次基础参数；运行中的作业只读。
struct ImageBatchEditOverridesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var jobs = JobStore.shared
    @ObservedObject private var presetStore = ImageAdjustPresetStore.shared
    @State private var selectedJobID: UUID?
    @State private var manifest: ImageBatchEditManifestCore.Manifest?
    @State private var errorText: String?
    @State private var messageText: String?
    @State private var editingItemID: UUID?
    @State private var editingBase = false
    @State private var editFormat = "jpeg"
    @State private var editQuality = 0.9
    @State private var editLongEdge = ""
    @State private var editCutout = false
    @State private var editPresetName = ""

    private var batchJobs: [JobRecord] {
        jobs.jobs.filter { $0.source == "image-batch-edit" }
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
            subtitle: String(localized: "Give individual images their own format, quality, long edge or cutout; others follow the batch defaults."),
            width: 680,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if batchJobs.isEmpty {
                        Text(String(localized: "No batch edit jobs yet."))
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
                            .accessibilityIdentifier("image.batchEdit.overrides.jobPicker")
                            Spacer()
                            Button(String(localized: "Clear All Overrides")) { clearAll() }
                                .controlSize(.small)
                                .disabled(isJobActive || manifest == nil)
                                .accessibilityIdentifier("image.batchEdit.overrides.clearAll")
                        }
                        if let errorText {
                            Text(errorText)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("image.batchEdit.overrides.error")
                        }
                        if let messageText {
                            Text(messageText)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("image.batchEdit.overrides.message")
                        }
                        if isJobActive {
                            Text(String(localized: "The batch is still running — editing overrides is available after it finishes."))
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }
                        if let manifest {
                            baseHeader(manifest)
                            if editingBase {
                                editForm(isBase: true)
                            }
                            Text(String(format: String(localized: "%lld item(s) · %lld done"), Int64(manifest.items.count), Int64(manifest.items.filter { $0.state == .done }.count)))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(manifest.items.enumerated()), id: \.element.id) { index, item in
                                        itemRow(item, index: index, in: manifest)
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
                    editingBase = false
                    errorText = nil
                    messageText = nil
                    reload()
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("image.batchEdit.overrides.sheet")
    }

    // MARK: - Base header

    private func baseHeader(_ manifest: ImageBatchEditManifestCore.Manifest) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Batch defaults"))
                    .font(.system(size: 11, weight: .semibold))
                Text(summary(manifest.operation))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Edit Base…")) {
                beginBaseEdit(manifest)
            }
            .controlSize(.small)
            .disabled(isJobActive)
            .accessibilityIdentifier("image.batchEdit.overrides.editBase")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }

    // MARK: - Rows

    private func stateLabel(_ state: ImageBatchEditManifestCore.ItemState) -> String {
        switch state {
        case .pending: return String(localized: "Pending")
        case .done: return String(localized: "Done")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        case .skipped: return String(localized: "Skipped")
        }
    }

    private func stateColor(_ state: ImageBatchEditManifestCore.ItemState) -> Color {
        switch state {
        case .done: return .green
        case .failed: return .red
        case .cancelled: return .orange
        case .pending, .skipped: return .secondary
        }
    }

    @ViewBuilder
    private func itemRow(_ item: ImageBatchEditManifestCore.Item, index: Int,
                         in manifest: ImageBatchEditManifestCore.Manifest) -> some View {
        let editable = !isJobActive && item.state != .done
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: item.state == .done ? "checkmark.circle.fill"
                      : (item.state == .failed ? "xmark.circle.fill" : "circle"))
                    .font(.system(size: 11))
                    .foregroundStyle(stateColor(item.state))
                Text((item.sourceRelativePath as NSString).lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(stateLabel(item.state))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                if item.override != nil {
                    let invalid = ImageBatchEditManifestCore.overrideValidationCode(item.override!)
                    Text(invalid == nil ? String(localized: "Custom") : String(localized: "Invalid override"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(invalid == nil ? appAccent : .red)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill((invalid == nil ? appAccent : Color.red).opacity(0.14)))
                }
                Spacer()
                Button(String(localized: "Edit…")) { beginEdit(item, in: manifest) }
                    .controlSize(.small)
                    .disabled(!editable)
                    .accessibilityIdentifier("image.batchEdit.overrides.edit.\(index)")
                Button(String(localized: "Reset")) { reset(item) }
                    .controlSize(.small)
                    .disabled(!editable || item.override == nil)
                    .accessibilityIdentifier("image.batchEdit.overrides.reset.\(index)")
            }
            let effective = ImageBatchEditManifestCore.effectiveOperation(for: item, manifest: manifest)
            Text(summary(effective))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let code = item.errorCode {
                Text(code.rawValue)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.red)
            }
            if editingItemID == item.id {
                editForm(isBase: false)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("image.batchEdit.overrides.row.\(index)")
    }

    private func editForm(isBase: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(String(localized: "Format")).font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $editFormat) {
                    Text("JPEG").tag("jpeg")
                    Text("PNG").tag("png")
                    Text("HEIC").tag("heic")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 180)
                .accessibilityIdentifier("image.batchEdit.overrides.format")
                Text(String(localized: "Long edge")).font(.caption).foregroundStyle(.secondary)
                TextField(String(localized: "auto"), text: $editLongEdge)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .accessibilityIdentifier("image.batchEdit.overrides.longEdge")
            }
            HStack(spacing: 8) {
                Text(String(localized: "Quality")).font(.caption).foregroundStyle(.secondary)
                Slider(value: $editQuality, in: 0.1...1)
                Text("\(Int((editQuality * 100).rounded()))%")
                    .font(.system(size: 10, design: .monospaced))
                    .frame(width: 36, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Toggle(String(localized: "Cutout (PNG only)"), isOn: $editCutout)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .disabled(editFormat != "png")
                Picker(String(localized: "Adjust preset"), selection: $editPresetName) {
                    Text(String(localized: "None")).tag("")
                    ForEach(presetStore.presets) { preset in
                        Text(preset.name).tag(preset.name)
                    }
                }
                .controlSize(.small)
                .frame(maxWidth: 220)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Cancel")) {
                    editingItemID = nil
                    editingBase = false
                }
                .controlSize(.small)
                Button(isBase ? String(localized: "Save Base") : String(localized: "Set Override")) {
                    saveEdit(isBase: isBase)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier(isBase ? "image.batchEdit.overrides.saveBase" : "image.batchEdit.overrides.saveOverride")
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }

    // MARK: - Helpers

    private func summary(_ op: ImageBatchEditManifestCore.Operation) -> String {
        var parts: [String] = [
            op.format.uppercased(),
            "Q \(Int((op.quality * 100).rounded()))%",
        ]
        parts.append(op.longEdge.map { String(format: String(localized: "long edge %lld"), Int64($0)) }
                    ?? String(localized: "Original size"))
        if op.cutout { parts.append(String(localized: "cutout")) }
        if let preset = op.presetName, !preset.isEmpty { parts.append(preset) }
        if op.adjustJSON != nil && (op.presetName ?? "").isEmpty {
            parts.append(String(localized: "inline adjust"))
        }
        return parts.joined(separator: " · ")
    }

    private func reload() {
        let id = selectedJobID ?? batchJobs.first?.id
        if selectedJobID == nil { selectedJobID = id }
        guard let id else { manifest = nil; return }
        switch ImageBatchEditStore.shared.manifestSnapshot(jobID: id) {
        case .success(let snapshot):
            manifest = snapshot
        case .failure(let failure):
            manifest = nil
            errorText = failure.code
        }
    }

    private func beginEdit(_ item: ImageBatchEditManifestCore.Item,
                           in manifest: ImageBatchEditManifestCore.Manifest) {
        let effective = ImageBatchEditManifestCore.effectiveOperation(for: item, manifest: manifest)
        editingBase = false
        editingItemID = item.id
        loadForm(effective)
    }

    private func beginBaseEdit(_ manifest: ImageBatchEditManifestCore.Manifest) {
        editingItemID = nil
        editingBase = true
        loadForm(manifest.operation)
    }

    private func loadForm(_ op: ImageBatchEditManifestCore.Operation) {
        editFormat = op.format.lowercased()
        editQuality = min(1, max(0.1, op.quality))
        editLongEdge = op.longEdge.map(String.init) ?? ""
        editCutout = op.cutout
        editPresetName = op.presetName ?? ""
    }

    private func currentOperation(from base: ImageBatchEditManifestCore.Operation) -> ImageBatchEditManifestCore.Operation {
        let trimmedEdge = editLongEdge.trimmingCharacters(in: .whitespacesAndNewlines)
        let longEdge: Int? = trimmedEdge.isEmpty ? nil : Int(trimmedEdge)
        var op = base
        op.format = editFormat
        op.quality = editQuality
        op.longEdge = longEdge
        op.cutout = editCutout
        op.presetName = editPresetName.isEmpty ? nil : editPresetName
        // 切换 preset 时清掉旧的内联参数，避免覆盖 preset 生效（保留 adjustJSON 仅当无 preset）。
        if !editPresetName.isEmpty { op.adjustJSON = nil }
        if op.cutout { op.format = "png" }
        return op
    }

    private func saveEdit(isBase: Bool) {
        guard let jobID = selectedJobID, let manifest else { return }
        if !editLongEdge.trimmingCharacters(in: .whitespaces).isEmpty, Int(editLongEdge) == nil {
            errorText = "invalid-long-edge"
            return
        }
        if isBase {
            let op = currentOperation(from: manifest.operation)
            switch ImageBatchEditStore.shared.updateBaseOperation(jobID: jobID, operation: op) {
            case .success(let affected):
                editingBase = false
                errorText = nil
                messageText = String(format: String(localized: "Base updated for %lld item(s)."), Int64(affected))
                reload()
            case .failure(let failure):
                errorText = failure.code
            }
            return
        }
        guard let itemID = editingItemID,
              let item = manifest.items.first(where: { $0.id == itemID }) else { return }
        let base = item.override ?? manifest.operation
        let op = currentOperation(from: base)
        switch ImageBatchEditStore.shared.updateOverride(jobID: jobID, itemID: itemID, operation: op) {
        case .success:
            editingItemID = nil
            errorText = nil
            reload()
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func reset(_ item: ImageBatchEditManifestCore.Item) {
        guard let jobID = selectedJobID else { return }
        switch ImageBatchEditStore.shared.updateOverride(jobID: jobID, itemID: item.id, operation: nil) {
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
        switch ImageBatchEditStore.shared.clearAllOverrides(jobID: jobID) {
        case .success:
            errorText = nil
            editingItemID = nil
            reload()
        case .failure(let failure):
            errorText = failure.code
        }
    }
}
