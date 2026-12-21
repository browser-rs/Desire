import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// PPTX 幻灯片文字就地编辑（v0.9.5 件 7-1）：按 slide/备注页列出可编辑段落，
/// 只改文字；保存走 `PptxTextPatcher`（其余部件逐字节保留、写前 .bak）。
struct PresentationTextEditorSheet: View {
    let fileURL: URL
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var parts: [PptxTextPatcher.PartParagraphs] = []
    @State private var tableParts: [PptxTextPatcher.PartTables] = []
    @State private var values: [String: String] = [:]
    @State private var tableValues: [String: String] = [:]
    @State private var loading = true
    @State private var saving = false
    @State private var status: String?
    @State private var sourceSnapshot: OfficeSourceSnapshot?
    @State private var conflictStamp: OfficeSourceVersionCore.Stamp?
    @State private var showConflict = false

    var body: some View {
        DesireSheetScaffold(
            icon: "textformat",
            title: "Edit Slide Text",
            subtitle: fileURL.lastPathComponent,
            width: 760,
            height: 620,
            actions: {
                Text("Only text changes; layout, theme, images and animations stay as-is.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if parts.isEmpty && tableParts.isEmpty {
                Text("No editable text found in this presentation.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(parts, id: \.key) { part in
                            partSection(part)
                        }
                        ForEach(tableParts, id: \.key) { part in
                            ForEach(part.tables, id: \.index) { table in
                                tableSection(part, table)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 440)
            }
                }
            },
            footer: { footer })
        .accessibilityIdentifier("ppt.texteditor.sheet")
        .task { await load() }
        .sheet(isPresented: $showConflict) {
            if let snapshot = sourceSnapshot {
                OfficeSourceConflictSheet(
                    fileName: fileURL.lastPathComponent,
                    opened: snapshot.stamp,
                    current: conflictStamp,
                    onReload: {
                        showConflict = false
                        Task { await load() }
                    },
                    onSaveCopy: {
                        showConflict = false
                        Task { await saveCopy() }
                    },
                    onCancel: { showConflict = false })
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "textformat")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Edit Slide Text")
                    .font(.system(size: 14, weight: .semibold))
                Text(fileURL.lastPathComponent)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Only text changes; layout, theme, images and animations stay as-is.")
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let status {
                Text(status)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .disabled(saving)
            Button("Save") { Task { await save() } }
                .buttonStyle(.borderedProminent)
                .disabled(saving || loading || (parts.isEmpty && tableParts.isEmpty))
        }
    }

    private func partSection(_ part: PptxTextPatcher.PartParagraphs) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(part.notes
                     ? String(format: String(localized: "Slide %lld — Speaker Notes"), part.slide)
                     : String(format: String(localized: "Slide %lld"), part.slide))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            ForEach(part.paragraphs, id: \.index) { paragraph in
                row(paragraph, key: key(part, paragraph))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
    }

    private func row(_ paragraph: PptxTextCore.Paragraph, key: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(paragraph.index)")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            Text(paragraph.role.rawValue)
                .font(.system(size: 8.5, weight: .medium))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.secondary.opacity(0.14)))
            if paragraph.editable {
                TextField(paragraph.shapeName.isEmpty ? "New text" : paragraph.shapeName,
                          text: Binding(
                            get: { values[key] ?? paragraph.text },
                            set: { values[key] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
            } else {
                Text(paragraph.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Image(systemName: "lock")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .help("Group shapes are read-only in this version")
            }
        }
    }

    private func key(_ part: PptxTextPatcher.PartParagraphs,
                     _ paragraph: PptxTextCore.Paragraph) -> String {
        "\(part.slide)|\(part.notes ? 1 : 0)|\(paragraph.index)"
    }

    private func tableSection(_ part: PptxTextPatcher.PartTables,
                              _ table: PptxTableCore.Table) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let format = part.notes
                ? String(localized: "Slide %lld — Notes Table %lld")
                : String(localized: "Slide %lld — Table %lld")
            Text(String(format: format, part.slide, table.index))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(table.cells, id: \.cellKey) { cell in
                tableCellRow(cell, part: part, table: table)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
    }

    private func tableCellRow(_ cell: PptxTableCore.Cell,
                              part: PptxTextPatcher.PartTables,
                              table: PptxTableCore.Table) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("R\(cell.row)C\(cell.col)")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
            if cell.editable {
                TextField("Cell text", text: Binding(
                    get: { tableValues[tableKey(part, table, cell)] ?? cell.text },
                    set: { tableValues[tableKey(part, table, cell)] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
            } else {
                Text(cell.text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Image(systemName: "lock")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .help(tableReason(cell.reason))
            }
        }
    }

    private func tableKey(_ part: PptxTextPatcher.PartTables,
                          _ table: PptxTableCore.Table,
                          _ cell: PptxTableCore.Cell) -> String {
        "\(part.slide)|\(part.notes ? 1 : 0)|\(table.index)|\(cell.row)|\(cell.col)"
    }

    private func tableReason(_ reason: String?) -> String {
        switch reason {
        case "merged": return String(localized: "Merged cells are read-only in this version")
        case "nested table": return String(localized: "Nested tables are read-only in this version")
        case "no text body": return String(localized: "This cell has no editable text body")
        default: return String(localized: "This cell is read-only")
        }
    }

    private func load() async {
        let snapshot = OfficeSourceSnapshot(sourceURL: fileURL)
        sourceSnapshot = snapshot
        let url = snapshot?.originalURL ?? fileURL
        let loaded = await Task.detached {
            (PptxTextPatcher.paragraphs(in: url), PptxTextPatcher.tables(in: url))
        }.value
        parts = loaded.0 ?? []
        tableParts = loaded.1 ?? []
        var seed: [String: String] = [:]
        for part in parts {
            for paragraph in part.paragraphs {
                seed[key(part, paragraph)] = paragraph.text
            }
        }
        values = seed
        var tableSeed: [String: String] = [:]
        for part in tableParts {
            for table in part.tables {
                for cell in table.cells {
                    tableSeed[tableKey(part, table, cell)] = cell.text
                }
            }
        }
        tableValues = tableSeed
        loading = false
    }

    private func sourceStillMatches() -> Bool {
        guard let snapshot = sourceSnapshot else {
            status = String(localized: "Could not read this .pptx file.")
            return false
        }
        switch snapshot.currentCheck() {
        case .match:
            return true
        case .changed(_, let current):
            conflictStamp = current
            showConflict = true
            return false
        case .missing:
            status = String(localized: "The source file no longer exists.")
            return false
        case .unreadable:
            status = String(localized: "The source file could not be read.")
            return false
        }
    }

    private func save() async {
        var edits: [PptxTextPatcher.Edit] = []
        for part in parts {
            for paragraph in part.paragraphs where paragraph.editable {
                let text = values[key(part, paragraph)] ?? paragraph.text
                guard text != paragraph.text else { continue }
                edits.append(PptxTextPatcher.Edit(slide: part.slide, notes: part.notes,
                                                  paragraph: paragraph.index, text: text))
            }
        }
        var tableEdits: [PptxTextPatcher.TableEdit] = []
        for part in tableParts {
            for table in part.tables {
                for cell in table.cells where cell.editable {
                    let text = tableValues[tableKey(part, table, cell)] ?? cell.text
                    guard text != cell.text else { continue }
                    tableEdits.append(PptxTextPatcher.TableEdit(
                        slide: part.slide, notes: part.notes, table: table.index,
                        row: cell.row, col: cell.col, text: text))
                }
            }
        }
        guard !edits.isEmpty || !tableEdits.isEmpty else {
            status = String(localized: "No changes to save.")
            return
        }
        guard sourceStillMatches() else { return }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginBackup(for: fileURL) {
        case .failure(let error):
            status = error.rawValue
            return
        case .success(let value):
            receipt = value
        }
        guard sourceStillMatches() else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return
        }
        saving = true
        let url = fileURL
        let applied = await Task.detached {
            PptxTextPatcher.update(file: url, edits: edits, tableEdits: tableEdits)
        }.value
        saving = false
        guard let applied else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            status = String(localized: "Could not save this .pptx in place — the original file is unchanged.")
            return
        }
        if applied == 0 {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            status = String(localized: "Nothing was applied (read-only or out-of-range items are skipped).")
            return
        }
        OfficeBackupHistoryService.commitBackup(receipt)
        onSaved()
        dismiss()
    }

    private func saveCopy() async {
        guard let snapshot = sourceSnapshot else { return }
        var edits: [PptxTextPatcher.Edit] = []
        for part in parts {
            for paragraph in part.paragraphs where paragraph.editable {
                let text = values[key(part, paragraph)] ?? paragraph.text
                guard text != paragraph.text else { continue }
                edits.append(PptxTextPatcher.Edit(slide: part.slide, notes: part.notes,
                                                  paragraph: paragraph.index, text: text))
            }
        }
        var tableEdits: [PptxTextPatcher.TableEdit] = []
        for part in tableParts {
            for table in part.tables {
                for cell in table.cells where cell.editable {
                    let text = tableValues[tableKey(part, table, cell)] ?? cell.text
                    guard text != cell.text else { continue }
                    tableEdits.append(PptxTextPatcher.TableEdit(
                        slide: part.slide, notes: part.notes, table: table.index,
                        row: cell.row, col: cell.col, text: text))
                }
            }
        }
        guard !edits.isEmpty || !tableEdits.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-copy." + fileURL.pathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileURL.pathExtension) ?? .data]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let ok = snapshot.saveCopy(to: output) { work in
            (PptxTextPatcher.update(file: work, edits: edits, tableEdits: tableEdits) ?? 0) > 0
        }
        if ok {
            onSaved()
            dismiss()
        } else {
            status = String(localized: "Could not save a copy.")
        }
    }
}

private extension PptxTextPatcher.PartParagraphs {
    var key: String { "\(slide)|\(notes ? 1 : 0)" }
}

private extension PptxTextPatcher.PartTables {
    var key: String { "\(slide)|\(notes ? 1 : 0)" }
}

private extension PptxTableCore.Cell {
    var cellKey: Int { row * 10_000 + col }
}
